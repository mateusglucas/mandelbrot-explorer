# Mandelbrot Explorer

Mandelbrot set explorer on the Tang Nano 20K (GW2AR-18).
1280×720×8 framebuffer in SIP SDRAM (nand2mario controller), shown 1:1 as HDMI 720p30.
Pan and zoom over UART at 115200 8N1 (default port `/dev/ttyUSB1`).

Coordinates are Q4.32 (36 bits, 4 integer). The iteration cap is 1023, zoom runs from 0 to 25, and one pan step is 32 pixels. `clk_calc` / SDRAM are 64.8 MHz (phase-shifted clock out); the pixel clock is 37.125 MHz (720p30).

```mermaid
flowchart TB
  UART --> commands --> navigator
  navigator -->|"center, zoom, offsets"| pixel_map
  scheduler -->|"row, col"| pixel_map
  pixel_map --> iterator -->|"wr_*"| sdram_fb
  sdram_fb -->|"line buffers"| video --> HDMI
```

The iterator is a 4-deep recirculating pipeline (up to four pixels in flight), held while a pixel waits for SDRAM accept. Reset and zoom recompute the whole frame; a pan only rescans the newly exposed strip. Circular `offset_x` / `offset_y` apply on write addresses and on SDRAM line-fill / readout.

## Navigate

```
w a s d  or arrows    pan
e  +  =               zoom in
q  -  _               zoom out
r                     reset (center, zoom 0)
```

`make serial` opens the port. Leave `screen` with Ctrl+A, then K, then y.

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
make build     # Gowin bitstream (top.v wraps main for O_sdram_*)
make flash
make serial    # UART nav (default: /dev/ttyUSB1)
make all       # build && flash
make clean
```

## TODO

- [x] Pipeline the compute path to raise `clk_calc`
- [x] Reuse already computed pixels on pan (only redraw the newly exposed strip)
- [x] Move the framebuffer to external SDRAM
- [x] 1280×720@30 framebuffer shown 1:1
- [ ] Add schematic
- [ ] Add sample images
- [ ] Load palette from an external file
- [ ] Parameterize video timing and FB→screen scale
