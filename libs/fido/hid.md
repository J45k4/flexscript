# USB FIDO2 transport

[device.flex](device.flex) discovers USB authenticators through Linux
`hidraw`. [hid.flex](hid.flex) implements synchronous CTAPHID on Linux
x86-64 using native system calls and [common.flex](../crypto/common.flex).
One caller owns each handle and serializes its operations.

## API

| Function | Contract |
| --- | --- |
| `fido_find(start)` | Starting at an index from 0 through 63, return the first accessible FIDO interface index or −1. Opens, checks and closes each candidate without sending a command. |
| `fido_open_index(index, timeout_ms)` | Open the indexed `/dev/hidrawN`, validate its descriptor and allocate a CTAPHID channel. |
| `fido_open(path, timeout_ms)` | The same operation for a caller-selected NUL-terminated path. |
| `fido_hid_fd(fd, timeout_ms)` | Take ownership of a dedicated bidirectional fd, even on failure. Set close-on-exec and nonblocking mode and perform INIT. This entry point skips USB and descriptor checks. Only supply trusted endpoints with the framing described below. |
| `fido_hid_cancel_fd(dev, fd)` | Borrow a pollable descriptor for cancellation, or disable with −1. Returns 1 on success, 0 on invalid arguments. |
| `fido_hid_cbor(dev, request, n, out, cap)` | Send the complete CTAP request including the opcode. Return the complete response length including the status byte, or a negative error. |
| `fido_close(dev)` | Close the owned fd, wipe and free the handle, and return 0. Accepts a null handle. Never reuse a freed handle. |

Open functions return a handle or 0. A discovery result identifies a
candidate at that instant. Opening rechecks the descriptor on the same
fd used for INIT, which also verifies CTAPHID version 2 and CBOR support.
A U2F-only interface can pass descriptor discovery and fail INIT. To try
the next interface, call `fido_find(index+1)` after a failed open.

An application normally uses [ctap2.flex](ctap2.flex) on top of this
transport. This lower-level helper sends `authenticatorGetInfo` to an
already open device and leaves the status byte in the caller's buffer.

```flex
import "fido/device.flex";

fn raw_info(dev,out,cap) {
    let request=cr_alloc(1);
    if !request {return -1;}
    store8(request,4);
    let n=fido_hid_cbor(dev,request,1,out,cap);
    cr_free(request,1);
    return n;
}
```

Provide readable request storage for 1–7,609 bytes and writable output
storage for `cap` bytes, with `cap>0`. Keep both spans valid and outside
the handle. A reply is staged privately until fully reassembled. An
error leaves the output untouched. A positive result can include a
nonzero CTAP status, so check `load8(out)` before using any payload.
The application owns and wipes its own buffers.

| Result | Meaning |
| --- | --- |
| −1 | Invalid arguments, insufficient reply capacity, I/O failure, CTAPHID error or malformed response |
| −2 | Exchange deadline expired or clock unavailable |
| −3 | Local cancellation |

Set `timeout_ms` from 1 through 2,147,483,647. INIT and each CBOR call
get separate monotonic deadlines. Fragment transfers, unrelated channels,
interruptions and keepalives all share the current deadline. Scheduling,
entropy readiness and time spent inside a device driver can delay return.

Set the cancellation fd **before** starting a request. Another thread
can signal a pipe or eventfd while this thread waits. Readiness, hangup
or error on that fd takes priority when the transport is ready too.
The library never drains or closes it. Keep the borrowed fd open until
disabled or the handle is closed. A cancelled or timed-out request
already sent to the device triggers one best-effort `CTAPHID_CANCEL`.
Cancellation cannot guarantee that the authenticator stopped processing
the operation. An exchange failure closes the transport and retires its
channel, preventing late replies from being reused. Call `fido_close`
and open a fresh handle before another operation. Argument errors
detected before an exchange leave the handle usable.

## Supported wire format

* Discovery follows the Linux `hidraw.h` range of 64 minors. It checks
  `HIDIOCGRAWINFO` for `BUS_USB`, then retrieves the report descriptor
  with `HIDIOCGRDESCSIZE` and `HIDIOCGRDESC`. The process needs read
  and write permission for the chosen interface.
* The supported descriptor profile has one FIDO application collection
  (page `0xf1d0`, usage 1), one 64-byte input (usage `0x20`) and one
  64-byte output (usage `0x21`). Report size is 8 bits and count is 64.
  Numbered reports, additional fields or collections, long items, global
  push/pop and unsupported descriptor forms are rejected. A matching
  descriptor identifies a protocol interface and supplies no device trust.
* Each Linux output report is 65 bytes with a zero report-number prefix.
  Input reports contain exactly 64 bytes. Packet sockets preserve these
  boundaries. Stream socket peers must supply the same fixed-size records.
  Short or oversized packet reports fail the exchange.
* INIT binds the reply to a fresh eight-byte nonce on the broadcast
  channel. The assigned channel must be neither zero nor broadcast.
  CBOR messages carry 57 bytes in the first report and up to 128
  continuations of 59 bytes each, with sequence numbers 0 through 127.
  The receiver ignores other channels and accepts processing and
  user-presence keepalives while waiting for the initial CBOR response.

## Checks and limits

Run from the repository root with a current compiler.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
python3 tests/fido/hid.py build/stage2
build/stage2 verify libs/fido/proofs/hid.flex --no-trusted --defer-memory-aliases \
    --circuit-gates=524287 --circuit-words=131072
```

The [native tests](tests/hid.flex) and [Python peer](../../tests/fido/hid.py)
exercise both native pipelines using synthetic descriptors, guard pages,
an anonymous memory file, private Unix socketpairs and pipes. They cover
boundary lengths, wire bytes, malformed reports, cancellation, deadline
behavior, cleanup and descriptor reuse. They never probe a physical
authenticator.

The [descriptor loop](device.flex) has checked read bounds and termination
for every readable descriptor up to 4,096 bytes. The additional
[source contracts](proofs/hid.flex) cover selected descriptor and framing
decisions, sequence and copy bounds, header layout, nonce and channel
checks, buffer separation, deadline arithmetic, poll decisions and channel
retirement. Some checks use fixed model buffers with symbolic contents.
These checks do not establish end-to-end protocol correctness, kernel
behavior, entropy quality, hardware interoperability, compiler correctness
or physical erasure.
