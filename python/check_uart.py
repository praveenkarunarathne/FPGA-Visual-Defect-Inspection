"""Check the board connection with uart_echo_top.bit loaded."""
import argparse
import sys


def check(port):
    import serial

    with serial.Serial(port, baudrate=115200, bytesize=serial.EIGHTBITS,
                       parity=serial.PARITY_NONE, stopbits=serial.STOPBITS_ONE,
                       timeout=2, write_timeout=2) as board:
        board.reset_input_buffer()
        for sent in (b"A", b"Z", b"\xff"):
            expected = bytes([(sent[0] + 1) & 0xff])
            board.write(sent)
            board.flush()
            received = board.read(1)
            if received != expected:
                raise RuntimeError(
                    f"Sent {sent!r}; expected {expected!r}; received "
                    f"{repr(received) if received else 'nothing (timeout)'}. "
                    "Confirm the COM port and program uart_echo_top.bit, not nexys_top.bit."
                )
            print(f"{sent!r} -> {received!r} OK")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", required=True, help="Windows COM port, e.g. COM5")
    args = parser.parse_args()
    try:
        check(args.port)
    except ModuleNotFoundError as exc:
        if exc.name != "serial":
            raise
        print("pySerial missing. Run: py -m pip install pyserial", file=sys.stderr)
        return 1
    except (OSError, RuntimeError) as exc:
        print(f"UART check failed: {exc}", file=sys.stderr)
        return 1
    print("UART verified: laptop -> FPGA -> laptop.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
