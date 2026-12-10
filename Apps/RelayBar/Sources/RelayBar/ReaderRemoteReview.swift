import Foundation

extension ReaderRemoteHelper {
    /// Bundled with the fixed host helper. All request data goes through its JSON stdin.
    static let reviewScript = #"""
import collections, fcntl, time, unicodedata
SEARCH_FOLDERS, SEARCH_FILES, SEARCH_BYTES = 3000, 20000, 64 * 1024**2
SEARCH_READS, SEARCH_READ_BYTES, SEARCH_READ_FILE = 64, 4 * 1024**2, 2 * 1024**2
COMMENT_BYTES = 1024**2

def fold_text(value):
    return ''.join(c for c in unicodedata.normalize('NFD', value.casefold()) if not unicodedata.combining(c))

def companion(name, media, stems):
    if os.path.splitext(name)[1].lower() in MEDIA | DOCUMENTS: return False
    prefix = name
    while os.path.splitext(prefix)[1]:
        prefix = os.path.splitext(prefix)[0]
        if prefix in media: return True
        if prefix in stems: return stems[prefix] == 1
    return False

def name_rank(name, query):
    if name.startswith(query): return 0
    at = name.find(query)
    while at >= 0:
        if at == 0 or not name[at-1].isalnum(): return 1
        at = name.find(query, at+1)
    return 2 if query in name else 3

def search_library(root, typed, files_mode=False):
    # Names (typed None) and files (files_mode) walk the library without reading text; files lists every regular file of
    # each folder, companions included, with its size, time and inode, for the Mac's search text sources.
    names_only = typed is None or files_mode
    typed = typed or ''
    query = fold_text(typed.strip())
    words = query.split()
    if len(typed.encode()) > 4096: raise ValueError('Invalid search query.')
    if not names_only and not words: return dict(search=dict(hits=[],files=0,folders=0,matched=0))
    if any(p.lower()=='.relaybar' for p in root.split('/')): raise ValueError('Reserved folder.')
    folders = files = used = matched = unreadable = 0
    queue = collections.deque([root])
    hits, notices = [], set()
    paths, modified, directories = [], [], []
    listing = []
    output_bytes = 512
    def append_path(rows, relative, extra=0):
        nonlocal output_bytes
        cost = len(json.dumps(relative)) + relative.count('/') + 2 + extra
        if output_bytes + cost > 7*1024**2:
            notices.add('Index output limit reached.')
            return False
        rows.append(relative)
        output_bytes += cost
        return True
    deadline = time.monotonic() + 23
    while queue:
        if time.monotonic() >= deadline:
            notices.add('Search time limit reached.'); break
        parent = queue.popleft()
        try: fd = directory(parent)
        except OSError:
            unreadable += 1; continue
        try:
            folders += 1
            regular = []
            with os.scandir(fd) as children:
                for child in children:
                    if time.monotonic() >= deadline: notices.add('Search time limit reached.'); break
                    name = child.name
                    if name.startswith('.') or any(ord(c)<32 or ord(c)==127 for c in name): continue
                    if names_only and any(unicodedata.category(c) in ('Cc','Cs') for c in name): continue
                    path = os.path.join(parent, name)
                    if child.is_dir(follow_symlinks=False):
                        if name in SKIPPED or (name == 'Archive' and is_managed(parent)): continue
                        if folders + len(queue) >= SEARCH_FOLDERS: notices.add('Folder limit reached.'); continue
                        if names_only and not files_mode and not append_path(directories, os.path.relpath(path,root)): break
                        queue.append(path)
                    elif child.is_file(follow_symlinks=False):
                        if files >= SEARCH_FILES: notices.add('File limit reached.'); break
                        files += 1; regular.append(name)
            if files_mode:
                rows = []
                for name in regular:
                    if time.monotonic() >= deadline: notices.add('Search time limit reached.'); break
                    try: info = os.stat(name, dir_fd=fd, follow_symlinks=False)
                    except OSError: continue
                    if not stat.S_ISREG(info.st_mode): continue
                    cost = len(json.dumps(name)) + 48
                    if output_bytes + cost > 7*1024**2:
                        notices.add('Index output limit reached.'); break
                    output_bytes += cost
                    rows.append([name, info.st_size, info.st_mtime_ns, info.st_ino])
                if rows:
                    folder = '' if parent == root else os.path.relpath(parent, root)
                    output_bytes += len(json.dumps(folder)) + 8
                    listing.append([folder, rows])
                regular = []
            media = {n for n in regular if os.path.splitext(n)[1].lower() in MEDIA}
            stems = collections.Counter(os.path.splitext(n)[0] for n in media)
            for name in regular:
                if time.monotonic() >= deadline: notices.add('Search time limit reached.'); break
                if companion(name, media, stems): continue
                path = os.path.join(parent, name)
                relative = os.path.relpath(path,root)
                if names_only:
                    # An incomplete directory may have a media owner beyond the cutoff.
                    if notices.intersection({'File limit reached.', 'Search time limit reached.', 'Index output limit reached.'}) and os.path.splitext(name)[1].lower() not in MEDIA | DOCUMENTS: continue
                    try: info = os.stat(name,dir_fd=fd,follow_symlinks=False)
                    except OSError: continue
                    if not stat.S_ISREG(info.st_mode): continue
                    if not append_path(paths,relative,32): break
                    modified.append(info.st_mtime)
                    continue
                folded_path = fold_text(relative)
                missing = [w for w in words if w not in folded_path]
                try:
                    s = os.stat(name, dir_fd=fd, follow_symlinks=False)
                    if not stat.S_ISREG(s.st_mode): continue
                    line = snippet = None
                    if missing:
                        if os.path.splitext(name)[1].lower() not in SEARCH_TEXT or s.st_size > 2*1024**2: continue
                        if used+s.st_size > SEARCH_BYTES: notices.add('Text read limit reached.'); continue
                        handle, actual = snapshot(path, entry(path,s))
                        with os.fdopen(handle,'rb') as stream: data = stream.read(s.st_size)
                        used += len(data)
                        if b'\0' in data: continue
                        body = data.decode('utf8')
                        folded = fold_text(body)
                        if not all(w in folded for w in missing): continue
                        for number, row in enumerate(body.splitlines(), 1):
                            content = fold_text(row)
                            positions = [content.find(w) for w in missing if w in content]
                            if positions:
                                line = number
                                start = max(0, min(positions)-40)
                                snippet = row[start:start+160].strip()
                                break
                        rank = 4
                    else: rank = name_rank(fold_text(name), query)
                    matched += 1
                    hit = dict(entry=entry(path,s),rank=rank,snippet=snippet,line=line)
                    hits.append(((rank,-s.st_mtime,fold_text(name),path),hit))
                    if len(hits) >= 400: hits = sorted(hits,key=lambda h:h[0])[:200]
                except (OSError, ValueError): continue
        except OSError: unreadable += 1
        finally: os.close(fd)
        if 'File limit reached.' in notices or 'Index output limit reached.' in notices: break
    if unreadable: notices.add('%d folders could not be read.' % unreadable)
    if files_mode:
        return dict(files=dict(folders=listing, notice=' '.join(sorted(notices)) or None))
    if names_only:
        return dict(names=dict(files=paths,modified=modified,folders=directories,notice=' '.join(sorted(notices)) or None))
    if matched > 200: notices.add('Showing the first 200 of %d host matches.' % matched)
    return dict(search=dict(hits=[h for _,h in sorted(hits,key=lambda h:h[0])[:200]],files=files,
                            folders=folders,matched=matched,notice=' '.join(sorted(notices)) or None))

def search_read(root, q):
    # Files the Mac's search text sources read: each a regular file inside the library, reached without following a
    # link, read only while it is the file listed (size, time and inode), at most 2 MiB each and 4 MiB in all.
    reads = q.get('reads')
    if not isinstance(reads, list) or not 1 <= len(reads) <= SEARCH_READS: raise ValueError('Invalid search read.')
    prefix = root.rstrip('/') + '/'
    total, out = 0, []
    for r in reads:
        path = check_path(r.get('path'))
        if not path.startswith(prefix) or any(p.lower()=='.relaybar' for p in path.split('/')):
            raise ValueError('Read outside the library.')
        size, modified, inode = r.get('size'), r.get('modified'), r.get('inode')
        if not all(isinstance(v, int) and v >= 0 for v in (size, modified, inode)): raise ValueError('Invalid search read.')
        if size > SEARCH_READ_FILE or total + size > SEARCH_READ_BYTES:
            out.append(dict(failed='limit')); continue
        try: fd, s = snapshot(path)
        except (OSError, ValueError):
            out.append(dict(failed='unreadable')); continue
        with os.fdopen(fd, 'rb') as stream:
            if [s.st_size, s.st_mtime_ns, s.st_ino] != [size, modified, inode]:
                out.append(dict(failed='changed')); continue
            data = stream.read(size + 1)
            after = os.fstat(stream.fileno())
            if len(data) != size or [after.st_size, after.st_mtime_ns] != [size, modified]:
                out.append(dict(failed='changed')); continue
        total += size
        out.append(dict(data=base64.b64encode(data).decode()))
    return dict(reads=out)

def child_dir(fd, name, create):
    if create:
        try: os.mkdir(name, 0o700, dir_fd=fd)
        except FileExistsError: pass
    return os.open(name, os.O_RDONLY | os.O_DIRECTORY | NOFOLLOW, dir_fd=fd)

def comment_snapshot(folder, name):
    try: fd = os.open(name, os.O_RDONLY | NOFOLLOW | os.O_NONBLOCK, dir_fd=folder)
    except FileNotFoundError: return {}
    with os.fdopen(fd, 'rb') as stream:
        s = os.fstat(fd)
        if not stat.S_ISREG(s.st_mode): raise ValueError('Comments must be a regular file.')
        stamp = fingerprint(s)
        if s.st_size > COMMENT_BYTES: return dict(fingerprint=stamp, unreadable=True)
        data = stream.read(COMMENT_BYTES+1)
        if len(data) > COMMENT_BYTES or fingerprint(os.fstat(fd)) != stamp: raise ValueError('Comments changed during read.')
        try: return dict(fingerprint=stamp, text=data.decode('utf8'))
        except UnicodeError: return dict(fingerprint=stamp, unreadable=True)

def review_document(q, root, saving):
    path = check_path(q['document'])
    if not path.startswith(root.rstrip('/')+'/') or any(p.lower()=='.relaybar' for p in path.split('/')):
        raise ValueError('Document is outside the library.')
    relative = os.path.relpath(path,root).split('/')
    if relative[0]=='Archive' and is_managed(root): raise ValueError('Comments are unavailable in Archive.')
    name = os.path.basename(path)
    if os.path.splitext(name)[1].lower() not in COMMENT_DOCUMENTS: raise ValueError('Choose a document.')
    if saving:
        data = q['commentText'].encode('utf8')
        if len(data)>COMMENT_BYTES: raise ValueError('Comments exceed 1 MiB.')
        decoded = json.loads(data)
        if decoded.get('format')!='relaybar-comments' or decoded.get('version')!=1 or not isinstance(decoded.get('comments'),list):
            raise ValueError('Unsupported comments format.')
        expected = q['fingerprint']
    parent = directory(os.path.dirname(path))
    try:
        document = os.stat(name, dir_fd=parent, follow_symlinks=False)
        if not stat.S_ISREG(document.st_mode): raise ValueError('Choose a regular document.')
        if os.path.splitext(name)[1].lower() not in DOCUMENTS:
            media = set()
            with os.scandir(parent) as children:
                for i, child in enumerate(children):
                    if i >= 10000: raise ValueError('Folder exceeds the listing limit.')
                    if os.path.splitext(child.name)[1].lower() in MEDIA and child.is_file(follow_symlinks=False): media.add(child.name)
            if companion(name, media, collections.Counter(os.path.splitext(n)[0] for n in media)):
                raise ValueError('Choose a primary document.')
        try:
            base = child_dir(parent,'.relaybar',saving)
            try: folder = child_dir(base,'comments',saving)
            finally: os.close(base)
        except FileNotFoundError:
            if saving: raise
            return dict(comments={})
        try:
            filename = name + '.json'
            if not saving: return dict(comments=comment_snapshot(folder,filename))
            fcntl.flock(folder,fcntl.LOCK_EX)
            current = comment_snapshot(folder,filename)
            if current.get('fingerprint','none') != expected: return dict(comments=dict(conflict=True))
            if current:
                previous = json.loads(current.get('text',''))
                if previous.get('format') not in ('relaybar-comments','frame-comments') or previous.get('version')!=1:
                    raise ValueError('Unsupported comments file.')
            tmp = '.' + uuid.uuid4().hex + '.tmp'
            fd = os.open(tmp,os.O_WRONLY|os.O_CREAT|os.O_EXCL|NOFOLLOW,0o600,dir_fd=folder)
            try:
                with os.fdopen(fd,'wb') as out:
                    out.write(data); out.flush()
                    if current:
                        mode = os.stat(filename, dir_fd=folder, follow_symlinks=False).st_mode
                        os.fchmod(out.fileno(), stat.S_IMODE(mode))
                    os.fsync(out.fileno())
                if fingerprint(os.stat(name,dir_fd=parent,follow_symlinks=False)) != fingerprint(document):
                    raise ValueError('Document changed. Refresh and retry.')
                if expected == 'none':
                    try: os.link(tmp,filename,src_dir_fd=folder,dst_dir_fd=folder,follow_symlinks=False)
                    except FileExistsError: return dict(comments=dict(conflict=True))
                else:
                    try: actual = fingerprint(os.stat(filename,dir_fd=folder,follow_symlinks=False))
                    except FileNotFoundError: actual = 'none'
                    if actual != expected: return dict(comments=dict(conflict=True))
                    os.replace(tmp,filename,src_dir_fd=folder,dst_dir_fd=folder)
            finally:
                try: os.unlink(tmp,dir_fd=folder)
                except FileNotFoundError: pass
            os.fsync(folder)
            return dict(comments=dict(fingerprint=fingerprint(os.stat(filename,dir_fd=folder,follow_symlinks=False))))
        finally: os.close(folder)
    finally: os.close(parent)
"""#
}
