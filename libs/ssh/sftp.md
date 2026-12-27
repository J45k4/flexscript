# SFTP v3

Import `"ssh/sftp.flex"` and pass an authenticated SSH connection to
`ssh_sftp_open(s)`. The client requests the `sftp` subsystem on one channel.
It uses the native [channel API](channel.flex), [wire codec](wire.flex) and
Linux x86-64 system calls. No SSH executable or external runtime library is
needed. Host verification and authentication belong to the caller's SSH setup.

```flex
fn copy_report(s) {
    let f=ssh_sftp_open(s);
    if !f {return 0;}
    let ok=ssh_sftp_get_limit(f,"reports/data.bin","download.bin",16777216);
    let closed=ssh_sftp_close(f);
    return ok && closed;
}
```

Open returns a context pointer or zero. Use it from one owner. While it
is open, leave the underlying SSH channel to SFTP. Close releases an open
directory, closes the channel and frees the context even on failure. The
caller still owns the SSH connection. Unless specified, calls return 1 for
success or 0 for failure. Check each result before using output.

## Transfers

| Call | Behavior |
| --- | --- |
| `ssh_sftp_get(f,remote,local)` | Create a new local file with a 1 GiB download limit. |
| `ssh_sftp_get_limit(f,remote,local,limit)` | Use an explicit nonnegative byte limit, up to 2^63−1. A zero limit permits only empty files. |
| `ssh_sftp_put(f,local,remote)` | Upload a regular file. Request exclusive remote creation with mode 0600. |
| `ssh_sftp_put_replace(f,local,remote)` | Explicitly allow remote creation or truncation. A server may follow a remote symlink. |

Downloads use FSTAT on the open remote handle. If present, the size must
fit the limit and agree with the bytes received, including a final EOF.
The client rejects known nonregular file types. A local file is staged with
an exclusive random name and mode 0600, subject to the process umask.
After both file handles close successfully, Linux `renameat2` with
`RENAME_NOREPLACE` publishes it in the same directory. Existing files and
symlinks are left alone, including destinations created during the download.
Choose a trusted parent directory. Parent lookup may follow symlinks. The
client attempts to unlink failed staging files. Interruption can leave a
`.flex-sftp-*` file. No fsync or crash durability guarantee is provided.

Uploads reject a symlink as the final local component and check the opened
file's type and size. An upload is visible on the server while in progress.
Failures can leave a partial remote file. The client never removes a remote
path automatically. Neither direction snapshots files being modified.

## Metadata, paths and directories

All paths are caller-selected, nonempty NUL-terminated byte strings up to
4095 bytes excluding the terminator. Keep input, output and context storage
valid and disjoint for each call. Output capacities include space for a NUL.

| Call | Behavior |
| --- | --- |
| `ssh_sftp_stat(f,path,a)`, `ssh_sftp_lstat(f,path,a)` | Fill the caller's attribute buffer. LSTAT inspects the final link itself. |
| `ssh_sftp_opendir(f,path)`, `ssh_sftp_closedir(f)` | Open or release the single directory iterator. |
| `ssh_sftp_readdir(f,name,cap,a)` | Return the name length in bytes, 0 at EOF or −1 on error. Pass 0 for `a` to skip attributes. |
| `ssh_sftp_realpath(f,path,out,cap)`, `ssh_sftp_readlink(f,path,out,cap)` | Return the path length in bytes or −1 on error. |
| `ssh_sftp_mkdir(f,path,mode)`, `ssh_sftp_chmod(f,path,mode)` | Permission bits 0 through 511. For example, 448 is octal 0700. |
| `ssh_sftp_rename(f,oldpath,newpath)` | Standard v3 RENAME. |
| `ssh_sftp_remove(f,path)`, `ssh_sftp_rmdir(f,path)` | Remove a file or an empty directory. |

Allocate `ssh_sftp_attrs_size()` bytes (56). Read native words with
`load64(a+offset)`. The flags at offset 0 indicate which other fields the
server supplied. Missing fields are zero. Bit 31 identifies extended
attributes, which are validated and skipped.

| Flag | Byte offsets and values |
| --- | --- |
| 1 | 8 size in bytes as an unsigned 64-bit value |
| 2 | 16 UID, 24 GID |
| 4 | 32 POSIX mode including type bits |
| 8 | 40 access time, 48 modification time in Unix seconds |

Use a 4096-byte name buffer for any accepted directory entry. A short
buffer leaves the current name available for retry. Close the directory
before other operations, including after EOF. The server may return `.`
and `..`. Names can include control bytes. Treat them as untrusted data,
escape them for display and never form local paths from them blindly.

## Errors and bounds

`ssh_sftp_status(f)` returns 0 after success or normal directory EOF, a
positive SFTP STATUS code for a server error, −1 for a local error or −2
for malformed replies and transport failures. If `ssh_sftp_failed(f)`
returns 1, close the context. A well-formed server rejection normally
allows another operation. The client never interprets server error text.

The client issues one request at a time, verifies response IDs and requires
version 3. It accepts packet bodies up to 256 KiB and handles up to 256
bytes. Stderr is discarded separately, up to 64 KiB per response. Binary
reads and writes use at most 32 KiB of payload per request and offsets
from 0 through 2^63−1. There is no request pipeline, recursion,
resume, extension negotiation or overall transfer timeout. Channel timeouts
apply to SSH I/O.

## Reproduce the checks

From the repository root, set `FLEXSCRIPT` to a current native compiler.

```sh
(
set -eu
export FLEXSCRIPT_LIB="$PWD/libs"
tmp=$(mktemp -d)
trap 'rm -f "$tmp/sftp-ir" "$tmp/sftp-direct" && rmdir "$tmp"' EXIT
for pipeline in ir direct; do
    "$FLEXSCRIPT" --native-pipeline "$pipeline" libs/ssh/tests/sftp.flex -o "$tmp/sftp-$pipeline"
    PATH='' "$tmp/sftp-$pipeline"
done
python3 tests/ssh/sftp.py "$FLEXSCRIPT"
"$FLEXSCRIPT" verify libs/ssh/proofs/sftp.flex --no-trusted --defer-memory-aliases
)
```

The [offline tests](tests/sftp.flex) substitute a fragmented byte stream
for the channel and check framing, binary handles, directory iteration,
transfer errors and guard pages. The [file fixture](../../tests/ssh/sftp.py)
uses Python's standard library and anonymous pipes to check exact request
bytes and local filesystem behavior in a private temporary directory. It
also races a new destination against publication. Neither test needs a
network connection or SSH credentials.

The [source contracts](proofs/sftp.flex) check selected production code
for packet sizes, request IDs, response headers, HANDLE and DATA fields,
short and canonical STATUS records, attribute layouts, request lengths
and offset arithmetic. They leave the complete protocol, transport,
filesystem, compiler and emitted code outside the proof.
