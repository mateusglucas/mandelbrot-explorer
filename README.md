# Mandelbrot Explorer

Mandelbrot set explorer on the Tang Nano 20K (GW2AR-18).
320×240×8 framebuffer in BSRAM, each pixel and line repeated 2× for HDMI 640×480.
Pan and zoom over UART at 115200 8N1 (default port `/dev/ttyUSB1`).

<p align="center">
  <img src="captures/seahorse.gif" alt="Zoom toward Seahorse Valley">
</p>

Coordinates are Q4.32 (36 bits, 4 integer). The iteration cap is 255, zoom runs from 0 to 25, and one pan step is 8 pixels. `clk_calc` is 135 MHz; the pixel clock is 25.2 MHz.

The iterator is a 4-deep recirculating pipeline (up to four pixels in flight). Reset and zoom recompute the whole frame; a pan only rescans the newly exposed strip. Video reads the framebuffer on the pixel clock.

## Schematic

Block diagrams. Full resolution: [core](docs/schematic_core.jpg), [video](docs/schematic_video.jpg), [PDF](docs/schematic.pdf).

Core datapath (UART → navigator → pixel map → iterator → memory):

<p align="center">
  <img src="docs/schematic_core.jpg" alt="Mandelbrot core datapath schematic" width="100%">
</p>

Video path (framebuffer → palette → TMDS → HDMI):

<p align="center">
  <img src="docs/schematic_video.jpg" alt="Video output path schematic" width="100%">
</p>

## Gallery

320×240, `max_iter = 255`.

<div align="center">

| | | |
| :---: | :---: | :---: |
| ![](captures/snowflake.png) | ![](captures/minibrot_deep.png) | ![](captures/spiral.png) |
| `(0.42451, -0.20753)` · zoom 10 | `(-1.78111, -0.00001)` · zoom 12 | `(-0.77116, -0.11535)` · zoom 11 |
| ![](captures/sun.png) | ![](captures/filaments.png) | ![](captures/minibrot.png) |
| `(0.01888, -0.65829)` · zoom 8 | `(0.35631, -0.64876)` · zoom 7 | `(-1.76878, -0.00174)` · zoom 5 |

</div>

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
- [x] Reuse already computed pixels on pan (only redraw the newly exposed strip)
- [ ] Move the framebuffer to external SDRAM → higher resolution
- [x] Add schematic
- [x] Add sample images
- [ ] Load palette from an external file
- [ ] Parameterize video timing and FB→screen scale
