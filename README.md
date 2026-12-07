# Mandelbrot Explorer

Mandelbrot set explorer on the Tang Nano 20K (GW2AR-18).
320×240×8 framebuffer in BSRAM, each pixel and line repeated 2× for HDMI 640×480.
Pan and zoom over UART at 1000000 8N1 (default port `/dev/ttyUSB1`).

Coordinates are Q4.32 (36 bits, 4 integer). The iteration cap is 255, zoom runs from 0 to 25, and one pan step is 8 pixels. `clk_calc` is 135 MHz; the pixel clock is 25.2 MHz.

```mermaid
flowchart TB
  UART --> commands --> navigator
  navigator -->|"center, zoom"| pixel_map
  scheduler -->|"row, col"| pixel_map
  pixel_map --> iterator --> memory --> video --> HDMI
```

The iterator is a 4-deep recirculating pipeline (up to four pixels in flight). Reset and zoom recompute the whole frame; a pan only rescans the newly exposed strip. Video reads the framebuffer on the pixel clock; a `p` dump takes the read port (~1 s at 1 Mbaud with idle gaps for the BL616 bridge), so HDMI may freeze until the transfer finishes.

## Navigate

```
w a s d  or arrows    pan
e  +  =               zoom in
q  -  _               zoom out
r                     reset (center, zoom 0)
p                     dump framebuffer over UART (raw 320×240×8)
```

For interactive nav **and** saving frames, use the host app (owns the serial port):

```bash
make host                    # or: uv run python tools/explorer_host.py
# each nav key settles then overwrites captures/live.png (~1 s dump)
# optional: --archive keeps frame_*.png too; --settle 4 if zoom looks stale
```

`make serial` is nav-only via `screen`. Leave `screen` with Ctrl+A, then K, then y. Do not run `host` and `serial` on the same port at once.

## Requirements

`make test`, `make check`, and `make lint` need GHDL and [uv](https://docs.astral.sh/uv/) on `PATH`.

`make build` and `make flash` also need:

- Gowin IDE at `~/gowin/IDE` (`GOWIN_HOME`)
- openFPGALoader at `~/openFPGALoader/build/openFPGALoader` (`OPENFPGALOADER`)

## Board access

To flash and open the serial port without `sudo`:

```bash
./tools/setup_fpga_access.sh
```

Then log out and back in (`dialout` group + FTDI udev rule).

## Build

```bash
make sync      # Python deps (uv)
make test      # VUnit (make test p=8 ARGS='*tb_pipe*')
make check     # GHDL analyze
make lint      # VSG
make fmt       # VSG --fix
make build     # Gowin bitstream
make flash
make serial    # UART nav via screen (default: /dev/ttyUSB1)
make host      # UART nav + save PNG dumps (FPGA palette)
make all       # build && flash
make clean
```

## TODO

- [x] Pipeline the compute path to raise `clk_calc`
- [x] Reuse already computed pixels on pan (only redraw the newly exposed strip)
- [ ] Move the framebuffer to external SDRAM → higher resolution
- [ ] Add schematic
- [ ] Add sample images
- [ ] Load palette from an external file
- [ ] Parameterize video timing and FB→screen scale
