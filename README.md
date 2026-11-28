# Mandelbrot Explorer

Mandelbrot set explorer on the Tang Nano 20K (GW2AR-18).

**Current branch (`feature/nand2mario-sdram`):** 1280×720×8 framebuffer in SIP SDRAM via the [nand2mario](https://github.com/nand2mario/sdram-tang-nano-20k) controller; HDMI 720p30.

**`main`:** 320×240×8 in BSRAM, each pixel/line repeated 2× for HDMI 640×480.
Pan and zoom over UART at 115200 8N1 (default port `/dev/ttyUSB1`).

Coordinates are Q4.32 (36 bits, 4 integer). The iteration cap is 255, zoom runs from 0 to 31, and one pan step is 8 pixels. On this branch `clk_calc` / SDRAM run at 64.8 MHz; the pixel clock is 37.125 MHz (720p30). The frame is static, so 30 Hz is enough and each scanline lasts long enough to fill from SDRAM. Full HD 60 Hz does not fit this HDMI serializer.

```mermaid
flowchart TB
  UART --> commands --> navigator
  navigator -->|"center, zoom"| pixel_map
  scheduler -->|"row, col"| pixel_map
  pixel_map --> iterator --> sdram_fb
  sdram_fb --> video --> HDMI
  sdram_fb --> SDRAM["nand2mario SDRAM"]
```

The iterator is a 4-deep recirculating pipeline. Any nav key restarts the scan. Video reads dual line buffers filled from SDRAM.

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
make build     # Gowin bitstream
make flash
make serial    # UART nav (default: /dev/ttyUSB1)
make all       # build && flash
make clean
```

## TODO

- [x] Pipeline the compute path to raise `clk_calc`
- [ ] Reuse already computed pixels on pan/zoom (only redraw the newly exposed region)
- [ ] Move the framebuffer to external SDRAM → higher resolution
- [ ] Add schematic
- [ ] Add sample images
- [ ] Load palette from an external file
- [ ] Parameterize video timing and FB→screen scale
