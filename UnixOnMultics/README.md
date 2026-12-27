The following are included with MR12.9 in >aml, but those marked with an
asterisk are newer versions (already installed in >aml on Gold Hill
Multics) that support unpacked16 and packed9 formats in addition
to dense9. Archive::Multics (see MulticsonUnix) supports all of these
formats for gzipped archives.

In >aml>bound_unix_tools_:
Convert from and to base64:
* decode_base64.pl1*
* encode_base64.pl1*

Minimal diff and patch:
* unix_diff.pl1
* unix_patch.pl1

gzip:
* gzip.pl1*
* gunzip.pl1*

In >aml>bound_secure_hash_:
SHA256 hash
* secure_hash_.pl1*
* sha256.pl1*

Dense9 file support
* convert_dense9_.pl1*

Include file:
* secure_hash_state.incl.pl1*

Not in standard Multics (can be used with calendar.Multics, listed under MulticsOnUnix),
OpenBSD-style calendar that also supports archives and a "calendar" search path; the
calendars to be included are specified in [hd]>PersonID.calendar:
* unix_calendar.pl1
* unix_calendar.info
