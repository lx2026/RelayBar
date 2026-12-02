# Task 096: Large libraries

Status: Active
Depends on: Tasks 090, 091, 094 and 095
Ledger: [UX parity](../system-specs/shared/ux-parity.md)

## Outcome

A library of 50,000 files opens, scans, searches and quits as smoothly as one of 3,000. Tasks 090 to 095 were measured at the size of the folder that was reported. The same measurements on a library fourteen times larger fall short wherever the work grows with the library instead of with the change. Timing checks at that size stay in the suite, so the next shortfall is a failing test and not a slow app.

## Measured before

Release build, the real window content in an off-screen window, one run each. The large library is local: 45,569 files in 5,131 folders, with 4,265 Markdown and plain-text files holding 40.5 MiB. The small one is the reported folder of Task 090.

| | 3,264 files | 45,569 files |
|---|---|---|
| Top level shown | 124 ms | 59 ms |
| Scan finished | 0.54 s | 10.8 s |
| Longest main-thread hold, open and scan | 108 ms | 917 ms |
| Search, first results | 0.31–0.36 s | 0.6–0.9 s |
| Search, complete | 0.44–0.67 s | 3.8–6.7 s, a repeated query included |
| Longest main-thread hold while searching | 36–68 ms | 248–289 ms |
| Quick Open, one query | 26–41 ms | 1.2–1.3 s |
| Footprint after the scan, Icons with Subfolders | 120 MiB | 647 MiB, and 917 MiB after five searches |
| Quit cleanup | 0.4 s | 3.5 s |

Search times count from the last keystroke and include the 200 ms typing wait. Walking the large tree under the scan's rules takes about one second.

Read in the code, not profiled:

- Quick Open lists and folds every name again for each query.
- The mobile app's File Search folds every name and path for each query, up to its limit of 20,000 names.
- The search text cache holds 16 million characters, counting each text twice, and empties itself when full. A library with more text reads its files again for every query.
- Each scan batch copies the whole file list on the main actor.

What holds the memory and the quit is not known.

## Other apps

- Mobile app: File Search uses the same rule and has the same fault at its own limits. It gets the same fix from the shared package and is held to the same lines.
- RelayBar: no change. It has no library search and no palette, and the host helper keeps Task 093's limits.

## Delivery Boundary

Included: `Apps/Frame`, `Apps/RelayBarMobile`, the search rule in `Packages/AppComposition`, their tests, the system specs, the unreleased notes and build numbers as needed.

Excluded: any change to what a search or the palette finds, or to the order of results; the host limits and the host helper; a search index that Frame saves on disk; search inside more kinds of file; a release.

## Work

1. **A probe that stays.** The opt-in folder-opening probe measures every row of the table in one run, on a library named when it is run and with a catalog on disk as the app has. Its figures before and after the change go in the verification record.
2. **Causes first.** For the memory, the quit and the long hold during the scan, the record says what was found to cause each and the measurement that shows it, before the fix.
3. **Fold once.** The shared rule gains a prepared form of a candidate: its name and path folded once, with whatever makes a non-match cheap to reject. Matching, ranking and emphasis take prepared candidates and give the results they give today. Frame's library search, Quick Open and the mobile File Search keep prepared candidates with their indexes, built off the main actor as files arrive, and none of them folds a candidate while answering a query.
4. **Quick Open.** A query only matches, ranks and takes the best rows, for a local library and for a host's names index alike. A newer query cancels the one before it.
5. **Scan.** The main actor's work for a batch grows with the batch, not with the library: no copy, sort or filter of the whole list for each batch, and views hear of changes no more often than they can draw them. The scan finishes in about the time the walk takes.
6. **Text between queries.** What search keeps of the text it has read holds a library of this size within a stated memory budget, and gives up the texts used longest ago first, never everything at once. A repeated or longer query reads no file that has not changed. Reads run several at a time and give way to a document being opened.
7. **Memory and quit.** Fix what step 2 finds.
8. **Mobile.** File Search is measured at 20,000 names and at the text index's limits and brought to the lines below.
9. **Timing tests that stay.** A generated tree of 5,000 folders and 50,000 files covers open and scan, name search, Quick Open and quit, with lines a debug build holds on a busy machine. Counting tests show that no query folds a candidate and that a repeated query reads no file. The existing 100,000-name tests check how long results take as well as how long the main actor was held.
10. **Records.** The verification record, the Frame, mobile and shared system specs and the unreleased notes.

## Acceptance

Measured by the probe in a release build on the large library above, unless a line says otherwise.

- **Scan.** It finishes within 5 s of opening, and the main thread is never held for more than 250 ms from opening until one second after it finishes.
- **Quick Open.** Rows for a query arrive within 100 ms, the first query after the palette opens included, and the same holds for a host's names index of 20,000 files.
- **Search.** First results arrive within 0.45 s of the last keystroke. A repeated or longer query is complete within 1 s of it, and the first text query after the scan within 2.5 s. The main thread is never held for more than 100 ms while a person types in search or in the palette.
- **Memory.** The footprint is under 300 MiB after the scan with Icons and Subfolders on, under 400 MiB after ten different searches, and no higher after ten more.
- **Quit.** Cleanup returns within 1 s with the library scanned.
- **The small library.** No row is worse than the worst run the probe measured before the change, as the verification record lists them, and the main thread is never held for more than 100 ms while a person types in search.
- **Same results.** Every shared fixture case for the search rule passes with its expected results unchanged, in Frame, the mobile app and the host helper.
- **Mobile.** On the Mac that runs the tests, File Search answers a query over 20,000 names within 100 ms and a text query at the index's limits within 300 ms.
- `./scripts/test.sh all` passes with warnings as errors and includes the timing tests, `./scripts/test.sh parity` reports no rows to fix, the mobile app builds for the iOS SDK, and `git diff --check` is clean.

## Manual evidence

The owner types in Quick Open and in search in the installed Frame with a large library open, and in File Search on a device.

## Deferred

A host search at its 20,000-file limit takes about 3.4 s a query when the helper runs locally without SSH. Its speed and limits belong to a later task.
