# 8-bit Asynchronous FIFO

## How it works

This project is a 16-entry, 8-bit **asynchronous (dual-clock) FIFO**. Data is written in one clock domain and read in another, independent clock domain:

- **Write clock:** the Tiny Tapeout system clock `clk`.
- **Read clock:** an external clock applied to `uio[2]` (`RD_CLK`).

Internals:

- **Storage:** a 16 x 8-bit register array, written on the rising edge of the write clock.
- **Pointers:** each domain keeps a 5-bit binary pointer (4 address bits plus a wrap bit) and a registered Gray-code copy of it.
- **Clock-domain crossing:** the Gray-coded write pointer is passed into the read domain, and the Gray-coded read pointer into the write domain, each through a 2-flop synchronizer. Only one bit of a Gray pointer changes per increment, so a synchronized pointer is always either the old or the new value, never a corrupted mix.
- **FULL** is computed in the write domain: the next Gray write pointer equals the synchronized Gray read pointer with its two most significant bits inverted.
- **EMPTY** is computed in the read domain: the next Gray read pointer equals the synchronized Gray write pointer.
- Both flags are registered and *pessimistic*: they assert immediately, but deassert only once the other domain's pointer has been synchronized (2-3 cycles of the observing clock). The FIFO can therefore never overflow or underflow.
- **Reset:** `rst_n` is an active-low asynchronous reset. Each domain has its own reset synchronizer (asynchronous assert, synchronous deassert): two rising-edge stages followed by a falling-edge stage, so the reset is released half a clock period away from the active edge. **Both clocks must be running** for reset to release.

Operations:

- **Write:** when `WR_EN` is high at a rising `clk` edge and `FULL` is low, `DATA_IN` is stored. Writes while `FULL` are ignored.
- **Read:** when `RD_EN` is high at a rising `RD_CLK` edge and `EMPTY` is low, the oldest entry appears on `DATA_OUT` after that edge (registered output). Reads while `EMPTY` are ignored and `DATA_OUT` holds its last value.

Pin summary:

| Pin | Direction | Domain | Function |
| --- | --- | --- | --- |
| `ui[7:0]` | in | write | `DATA_IN` |
| `uo[7:0]` | out | read | `DATA_OUT` |
| `uio[0]` | in | write | `WR_EN` |
| `uio[1]` | in | read | `RD_EN` |
| `uio[2]` | in | — | `RD_CLK` (read clock) |
| `uio[3]` | out | read | `EMPTY` |
| `uio[4]` | out | write | `FULL` |
| `clk` | in | — | write clock |
| `rst_n` | in | async | active-low reset |

Both clocks are constrained to 50 MHz (20 ns) in the timing constraints (`src/async_fifo.sdc`), and the two clocks are declared asynchronous to each other.

## How to test

### Simulation

From the `test` directory run:

```bash
make
```

The cocotb testbench drives the write clock on `clk` and an independent read clock on `uio_in[2]` (non-integer frequency ratio, offset phase). It checks:

1. Reset state: `EMPTY` = 1, `FULL` = 0, `DATA_OUT` = 0.
2. Filling the FIFO with 16 bytes: `FULL` asserts exactly after the 16th write.
3. A write while full is ignored.
4. Draining 16 bytes: data comes out in order, `EMPTY` asserts after the 16th read.
5. A read while empty is ignored and does not change `DATA_OUT`.
6. Random concurrent streaming of 120 bytes with a scoreboard, once with the write clock faster than the read clock and once the other way round.

### On the chip

1. Select the design and apply a slow clock on `clk` (write clock) and a separate clock on `uio[2]` (read clock), for example from the RP2040 on the demo board or a function generator. They can be any frequencies up to 50 MHz, and do not need to be related.
2. Pulse `rst_n` low, then release it with both clocks running. `EMPTY` (`uio[3]`) should be high and `FULL` (`uio[4]`) low.
3. Write: put a byte on `ui[7:0]`, hold `WR_EN` (`uio[0]`) high for one `clk` rising edge. Repeat. After 16 writes `FULL` goes high.
4. Read: hold `RD_EN` (`uio[1]`) high for one `RD_CLK` rising edge, then read `uo[7:0]`. Bytes come out in the order they were written. After the last byte `EMPTY` goes high.

A single-step setup works too: use the demo board's manual clock button for `clk` and a DIP switch / RP2040 GPIO toggled by hand for `RD_CLK`.

## External hardware

None required. A second clock source for `RD_CLK` (`uio[2]`) is needed; the RP2040 on the Tiny Tapeout demo board, a function generator, or a manually toggled switch all work.
