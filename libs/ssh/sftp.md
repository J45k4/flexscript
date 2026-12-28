# SFTP v3

Import `"ssh/sftp.flex"` and pass an authenticated SSH connection to
`ssh_sftp_open(s)`. The client requests the `sftp` subsystem on one channel.
It uses the native [channel API](channel.flex), [wire codec](wire.flex) and
Linux x86-64 system calls. On ARM64 use the [SSH cross-builder](arm64.md).
No SSH executable or external runtime library is needed. Host verification
and authentication belong to the caller's SSH setup.

```flex
fn copy_reports(s) {
    let f=ssh_sftp_open(s);
    if !f {return 0;}
    // Copy reports and its children to a new local directory, with
    // up to eight outstanding requests per file.
    let ok=ssh_sftp_download(f,"reports","download",1,0,8);
    let closed=ssh_sftp_close(f);
    return ok && closed;
}
```

Open returns a context pointer or zero. Use it from one owner. While it
is open, leave the underlying SSH channel to SFTP. Close releases an open
directory, closes the channel and frees the context even on failure. The
caller still owns the SSH connection. Unless specified, calls return 1 for
success or 0 for failure. Check each result before using output.

If sharing a connection, open SFTP with no channel selected. Save
`ssh_channel_current(s)` after opening. Select that handle before each
operation. A different selection gives a local error and sends nothing.
`ssh_sftp_close(f)` can also close the SFTP channel while another channel
is selected. It restores the other selection and never closes a replacement
for a stale handle.

## Files and directory trees

| Call | Direction |
| --- | --- |
| `ssh_sftp_download(f,remote,local,recursive,resume,depth)` | Remote source to local destination |
| `ssh_sftp_upload(f,local,remote,recursive,resume,depth)` | Local source to remote destination |

Both paths name the **exact** file or tree root. For example, the call
above copies `reports/april.csv` to `download/april.csv`. The destination's
parent must already exist. These functions require the server to report
the type and, for regular files, the size.

* `recursive` is 0 for a single regular file or 1 to also allow directories.
* `resume` is 0 to require a new destination or 1 to accept matching file
  prefixes and existing directories. Missing entries are created. Unrelated
  entries in an existing tree are left alone.
* `depth` is the maximum number of READ or WRITE requests in flight, from
  1 through 16. Use 1 for sequential requests. A directory walk transfers
  one file at a time, regardless of the window size.

The client matches replies to outstanding request IDs. DATA may arrive in
any order. Short reads retry only the unfilled part of their original
range, up to 64 retries per range. Unknown, duplicate and zero IDs, malformed
STATUS replies, wrong response types, empty DATA and oversized DATA make
the context unusable. After a local error or a well-formed server rejection,
the client stops submitting requests and drains the outstanding replies
before closing the handle. A broken stream takes precedence over any earlier
error.

### Publication and resume

New files request mode 0600 and new directories 0700, subject to the
respective umasks. Source ownership, timestamps and permission bits are
never applied. Each completed file is published independently. A later
failure can leave earlier files and directories in place.

* **Fresh downloads** require the advertised size, a final EOF, a
  matching LSTAT and a successful remote CLOSE. The client prefers an
  unnamed local inode (`O_TMPFILE`) and links it into the pinned parent
  without replacement.
  If opening an unnamed file fails, an exclusive random sibling and
  `renameat2(RENAME_NOREPLACE)` provide the fallback.
* **Fresh uploads** use exclusive creation of a random `.flex-sftp-*`
  sibling. The client records the open file's attributes and closes both
  handles before publishing by standard v3 RENAME. Before renaming or
  cleaning up a staging path it checks that the file type, mode and size
  still match. It also compares owners and modification times when both
  responses provide them. A failed transfer leaves an unverified path alone.
  This relies on the server honoring v3's no-replacement rule. The parent
  path must leave room for a 43-byte staging name. A failure can leave a
  staging file, especially after loss of the connection.
* **Resume** reads the entire existing prefix back from the remote side
  and compares it byte for byte with the local file. A mismatch or a
  destination longer than the source fails before any extension. Identical
  complete files need no writes. Verification transfers the full prefix
  from the server in either direction. Only the suffix is written.
* A resumed download takes a nonblocking exclusive advisory lock before
  extending a file and stages the suffix privately. After remote CLOSE,
  the client checks the local file's identity, size and timestamps and
  appends through the original descriptor. It refuses multiply linked
  local destinations. A resumed upload requires remote read and append
  permission to extend a file. It checks the prefix, EOF and file metadata
  through the open handle before sending suffix writes. Interrupted
  appends can leave partial results. A retry verifies the prefix again.

Choose trusted, stable parent directories on both sides and use a single
writer. SFTP v3 cannot pin remote parents, prevent concurrent path swaps,
identify remote hard links or force a dishonest server to honor file
semantics. No transfer snapshots a changing source, guarantees crash
durability or reconnects automatically.

### Path and resource limits

The tree APIs accept absolute or relative POSIX paths up to 4095 bytes,
including any appended child names. Each input path may have up to 128
components. Each component is 1–255 bytes. Empty components, trailing
slashes, `..`, backslashes, ASCII control bytes and DEL are rejected.
`.` is allowed as a source or an intermediate component. Use a named
destination. Directory listings may contain one `.` and one `..`, which
are skipped. Duplicate or unsafe child names fail the directory before
its children are copied. The server's display-oriented longname is ignored.

Local lookups open each parent relative to a pinned directory descriptor
without following links. Remote lookups check each parent and child with
LSTAT and recheck directories after listing or creating them. Symlinks
and special files fail the transfer. Each call accepts up to 32 directory
levels including the source root, 4096 child names across
the entire tree and 1 GiB of total source file sizes including verified
prefixes. Recursive transfers reserve a fixed 1 MiB name buffer and a
32 KiB index to detect duplicate names.

## Original single-file APIs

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
Failures can leave a partial remote file. Both original upload calls leave
remote cleanup to the caller. Neither direction snapshots files being modified.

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

The client verifies response IDs and requires version 3. It accepts packet
bodies up to 256 KiB and handles up to 256 bytes. Stderr is discarded
separately, up to 64 KiB per response. Binary reads and writes use at
most 32 KiB of payload per request and offsets
from 0 through 2^63−1. Metadata operations and the original single-file
APIs issue one request at a time. Channel timeouts apply to SSH I/O.
There is no overall transfer deadline or dependency on SFTP extensions.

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
"$FLEXSCRIPT" verify libs/ssh/proofs/sftp.flex --no-trusted --defer-memory-aliases \
    --circuit-gates=524287 --circuit-words=131072
)
```

The [offline tests](tests/sftp.flex) substitute a fragmented byte stream
for the channel and check framing, binary handles, ID wrap, out-of-order
replies, error recovery and guard pages. The [file fixture](../../tests/ssh/sftp.py)
uses anonymous pipes and a private directory. It withholds responses until
a full window arrives, checks exact ranges and bytes, and races destination
creation, replacement and modification against publication. These tests
need no network connection or SSH credentials.

Run `INTEROP=1 python3 tests/ssh/sftp.py "$FLEXSCRIPT"` as an unprivileged
user to also run the [OpenSSH fixture](../../tests/ssh/sftp_openssh.py).
It uses disposable keys and a temporary loopback-only server to check
large binary transfers across rekeys, recursive trees, prefix mismatches,
links, FIFOs, depth limits and independent SFTP channels on both native
compiler pipelines.

The [source contracts](proofs/sftp.flex) check selected production code
for packet sizes, request IDs, response headers, HANDLE and DATA fields,
short and canonical STATUS records, attribute layouts, request windows,
slot lookup, retry ranges, prefix admission, a 64-byte comparison, file
type and depth policy, name bounds and offset arithmetic. The complete
protocol, transport, filesystem, compiler and emitted code remain outside
the proof.
