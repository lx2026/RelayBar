extension ReaderRemoteHelper {
    /// The names the helper writes on a host, each with the name an earlier build wrote in its place, and the one rule
    /// for what an earlier build left there: the same rule as `EarlierNames` on the Mac. Only these functions read
    /// the table.
    static let namesScript = #"""
EARLIER = {
    '.relaybar': '.frame',
    'relaybar-comments': 'frame-comments',
    '.relaybar-remote': '.frame-remote',
    'RelayBar Remote Assets 1\n': 'Frame Remote Assets 1\n',
    '.relaybar-asset.json': '.frame-asset.json',
}

def both(current):
    # The current name and the earlier one: what is recognised or reserved under either.
    return (current, EARLIER[current])

def present(fd, name):
    try: os.stat(name, dir_fd=fd, follow_symlinks=False); return True
    except FileNotFoundError: return False
    except OSError: return True

def settle(fd, current, text=None, move=True, into=None):
    # The name to use in the folder open at fd. The current name if it is there or nothing is; else the earlier one,
    # renamed in place to the current one when move is set. Only a folder or a regular file is renamed, never a link
    # and never onto anything that exists, by descriptors relative to opened folders. A marker (text) gets its
    # current text. If the rename fails, the earlier one is used where it is and nothing else changes. With into,
    # the same name is moved from the folder at fd into the folder at into, and the folder to use is returned.
    target = fd if into is None else into
    earlier = current if into is not None else EARLIER[current]
    if present(target, current) or not present(fd, earlier):
        return target if into is not None else current
    kept = fd if into is not None else earlier
    if not move: return kept
    marker = None
    try:
        s = os.stat(earlier, dir_fd=fd, follow_symlinks=False)
        if stat.S_ISDIR(s.st_mode) and text is None:
            os.rename(earlier, current, src_dir_fd=fd, dst_dir_fd=target)
        elif stat.S_ISREG(s.st_mode):
            if text is not None:
                marker = os.open(earlier, os.O_RDWR | NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
                if os.read(marker, 1024) != EARLIER[text].encode(): return kept
            # A hard link publishes the current name only if nothing has it; the earlier name then goes.
            os.link(earlier, current, src_dir_fd=fd, dst_dir_fd=target, follow_symlinks=False)
            try: os.unlink(earlier, dir_fd=fd)
            except OSError:
                os.unlink(current, dir_fd=target); raise
            if marker is not None:
                # The current text is longer than the earlier one, so a failed write leaves the earlier text whole.
                data = text.encode()
                try:
                    if os.pwrite(marker, data, 0) != len(data): raise OSError(errno.EIO, 'Short write.')
                    os.ftruncate(marker, len(data)); os.fsync(marker)
                except OSError:
                    os.link(current, earlier, src_dir_fd=target, dst_dir_fd=fd, follow_symlinks=False)
                    os.unlink(current, dir_fd=target); raise
        else: return kept
    except OSError: return kept
    finally:
        if marker is not None: os.close(marker)
    return target if into is not None else current
"""#
}
