# FPGA-Based Visual Defect Inspection Using Sobel Edge Detection and Reference-Image Comparison
Size/position-tolerant hand-drawn box inspection on a Digilent Nexys A7-100T (xc7a100tcsg324-1).

Laptop: photo -> grayscale -> centre square crop -> 128x128 -> USB-UART (115200 8N1).
FPGA: mean brightness -> 3x3 Sobel -> edge map -> row/column projections (bounding box)
-> 2^21/w, 2^21/h divider -> 32x32 normalized grid -> dilation -> missing/extra vs reference
-> PASS / DEFECT + reason -> LEDs, 7-seg, RGB LED, VGA, 20-byte UART report.

## Folders
- rtl/         Verilog (top = nexys_top; first lab test = uart_echo_top)
- constraints/ nexys_a7_box.xdc (detector) and nexys_a7_echo.xdc (echo only).
- sim/         tb_top.v (self-checking, end-to-end via UART), run_all_sims.py, images/, expected/
- python/      box_model.py (bit-exact golden model), send_image.py, prep_image.py, make_test_images.py
- docs/        teaching page generator (index.html is the published page)

## Simulate (Icarus Verilog)
    cd sim && python run_all_sims.py        # 17 runs, RTL reply compared byte-by-byte with the model
Status (2026-12-02): 17/17 OK in Icarus Verilog 12. Not yet run in Vivado xsim.

## Build (Vivado)
For the Windows walkthrough and separate echo/detector projects, open START_HERE.md.
RTL project, part xc7a100tcsg324-1, add rtl/*.v + constraints/nexys_a7_box.xdc, top nexys_top,
Synthesis -> Implementation (check WNS >= 0) -> Bitstream -> Program.
Yosys estimate: ~12.8k LUT, ~4k FF, 4 RAMB36 + 1 RAMB18, 8 DSP48. Vivado timing not yet checked.

## Run
    pip install pillow pyserial
    python python/send_image.py --port COM5 photo.jpg
    python python/send_image.py --port COM5 --ref good_box.jpg
    python python/send_image.py --port COM5 --csv results.csv photos/*.jpg
    python python/send_image.py --model-only photos/*.jpg        # no board
`--sw` must equal the board switches SW[2:0] so the model comparison is meaningful.

## Packet formats
PC -> FPGA: A5 5A <'T'(0x54) test | 'R'(0x52) reference> + 16384 pixel bytes (row-major).
FPGA -> PC (20 B): B5, status{is_ref,square_mode,aspect_ok,extra_ok,miss_ok,size_ok,found,pass},
mean, thr[9:8], thr[7:0], xmin, xmax, ymin, ymax, missing(2), extra(2), cells(2), edges(2),
count, reason, XOR checksum of bytes 1..18.
Reasons: 0 PASS, 1 no object, 2 too small, 3 missing part, 4 extra/wrong shape, 5 not square.

## Controls
SW[1:0] Sobel threshold (mean, mean/2, 1.5*mean, mean/4) · SW[2] square mode ·
BTNC re-inspect last image · BTNU restore ideal reference · CPU_RESET reset.

## Tunables (keep box_inspector.v parameters and box_model.py constants equal)
MARGIN 4, MIN_PROJ 4, MIN_SIZE 24, T_MISS 2, T_EXTRA 5, MISS_LIMIT 6, EXTRA_LIMIT 24.
Synthetic limits: box 25-95 % of frame width, rotation about +/-5 deg, pen 0.8-3 mm.

## Reproducible Build

### Requirements
- AMD Vivado 2026.2 with Artix-7 support
- Valid Vivado license
- Nexys A7-100T (xc7a100tcsg324-1)
- Python and uv
- Icarus Verilog for RTL simulation

### Python Setup

    uv sync

### Create Vivado Projects

Run in the Vivado Tcl Console:

    source {/path/to/box/vivado/create_projects.tcl}

### Automated Build

From a fresh clone with Vivado on PATH:

    vivado -mode batch -source vivado/build_all.tcl

### RTL Regression

    cd sim
    uv run python run_all_sims.py

### Verification Status

- System clock: 100 MHz
- Implementation: Performance_ExplorePostRoutePhysOpt
- Achieved WNS: +0.041 ns
- Achieved WHS: +0.070 ns
- Physical FPGA verification: pending

Timing must be verified after every new build.
