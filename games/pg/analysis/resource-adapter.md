# Falcon GEMDOS resource adapter — PARTIALLY RESOLVED

`src/target/falcon/gemdos-resource-adapter.s` is a target platform seam, not a
DOS function. For the selected sequential successful path it maps the captured
logical stream identities `1EA39E` and `1EA39F` to up to two active GEMDOS file handles, removes the
leading `..\\` from the captured DOS resource paths so they resolve under the
Hatari GEMDOS root, and uses `Fopen`, `Fread`, and `Fclose`. `pg_read` accepts
item size/count and returns completed items. It preserves the common-code
adapter registers and requires complete reads up to 65,535 bytes. The scenario
stream stays open at the end of the represented inline range; GEMDOS process
termination closes it in the isolated fixture.

The Falcon030 4 MB Hatari fixture copies the unmodified locally extracted
PANZEQUP.EQP and GAME001.SCN into its isolated output folder. It runs the
startup, scenario setup, header, country and unit aliases through actual GEMDOS
file calls and compares 43,477 selected output bytes with original DOS. The
run's `result.json` retains emulator/tool/program, fixture and copied resource
hashes. The input arena combines captured scenario-loader entry with selected
pre-startup table bytes; this proves neither physical-hardware behavior nor a
connected boot. A scratch GAME001 copy with byte 37 changed fails the same
comparison, demonstrating that the test consumes the file contents. Original
assets and extracted game files were not altered.

This is not a general file API. More than two concurrent streams, any other logical handle,
other path layouts, zero/large/short reads, failures, save writes, actual TOS
installation layout, and comparison of CRT state or file positions remain
Unproven. On unsupported/error paths the adapter branches to an external
`pg_resource_error`; the fixture handler terminates with failure. Until a
production handler and broader contracts are established, this adapter is
restricted to the selected successful fixture route.

The 2026-10-26 map-chain fixture extends the selected route through SET/STM
loading, where SET remains open while STM opens and closes. The two-slot
adapter reads copies of both map resources and matches 46,194 selected DOS
bytes along the larger startup-to-map fixture. A modified SET byte 123 in a
scratch copy fails comparison. This selected nested-open evidence does not
prove arbitrary concurrency, logical-handle lifetime, errors or other paths.

The extended selected fixture also reads TACMAP.TGF through GEMDOS before the
scenario chain. Its five live table payloads are compared to DOS. Mutating a
byte in a separate scratch TACMAP copy fails the check. Table allocations in
that fixture still use captured virtual addresses and a strict fixture adapter;
the resource adapter does not provide a production allocator.
