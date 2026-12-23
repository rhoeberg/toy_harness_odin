# TODO

- [ ] Decode HTTP chunked responses (`Transfer-Encoding: chunked`): read the hex size line, take that many bytes, skip the `\r\n`, and repeat until the size is 0. A long reply can have several chunks, so stripping only the first size line isn't enough.
