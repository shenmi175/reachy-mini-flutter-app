from __future__ import annotations

import argparse
import signal
import sys

import gi

gi.require_version("Gst", "1.0")
gi.require_version("GLib", "2.0")
from gi.repository import GLib, Gst  # type: ignore[import-not-found]


BT_SAMPLE_RATE = 48000


def build_pipeline(output_device: str) -> Gst.Pipeline:
    pipeline = Gst.Pipeline.new("reachy-bt-mixer")
    silence = Gst.ElementFactory.make("audiotestsrc", "silence")
    in_convert = Gst.ElementFactory.make("audioconvert", "in-convert")
    in_resample = Gst.ElementFactory.make("audioresample", "in-resample")
    mixer = Gst.ElementFactory.make("audiomixer", "mixer")
    out_convert = Gst.ElementFactory.make("audioconvert", "out-convert")
    out_resample = Gst.ElementFactory.make("audioresample", "out-resample")
    out_caps = Gst.ElementFactory.make("capsfilter", "out-caps")
    sink = Gst.ElementFactory.make("alsasink", "bt-sink")

    elements = [silence, in_convert, in_resample, mixer, out_convert, out_resample, out_caps, sink]
    missing = [name for name, element in zip(("audiotestsrc", "audioconvert", "audioresample", "audiomixer", "audioconvert", "audioresample", "capsfilter", "alsasink"), elements) if element is None]
    if missing:
        raise RuntimeError(f"missing GStreamer elements: {', '.join(missing)}")

    silence.set_property("is-live", True)
    silence.set_property("wave", "silence")
    silence.set_property("volume", 0.0)
    out_caps.set_property("caps", Gst.Caps.from_string(f"audio/x-raw,rate={BT_SAMPLE_RATE},channels=2,format=S16LE"))
    sink.set_property("device", output_device)
    sink.set_property("buffer-time", 200000)

    for element in elements:
        pipeline.add(element)

    if not silence.link(in_convert):
        raise RuntimeError("failed to link silence -> audioconvert")
    if not in_convert.link(in_resample):
        raise RuntimeError("failed to link audioconvert -> audioresample")
    if not in_resample.link(mixer):
        raise RuntimeError("failed to link audioresample -> audiomixer")
    if not mixer.link(out_convert):
        raise RuntimeError("failed to link audiomixer -> output audioconvert")
    if not out_convert.link(out_resample):
        raise RuntimeError("failed to link output audioconvert -> output audioresample")
    if not out_resample.link(out_caps):
        raise RuntimeError("failed to link output audioresample -> capsfilter")
    if not out_caps.link(sink):
        raise RuntimeError("failed to link capsfilter -> alsasink")

    return pipeline


def run(output_device: str) -> int:
    Gst.init(None)
    loop = GLib.MainLoop()
    pipeline = build_pipeline(output_device)
    bus = pipeline.get_bus()
    bus.add_signal_watch()

    def on_error(_bus: Gst.Bus, message: Gst.Message) -> None:
        error, debug = message.parse_error()
        print(f"Bluetooth mixer error: {error.message}; {debug or ''}", file=sys.stderr, flush=True)
        loop.quit()

    def on_eos(_bus: Gst.Bus, _message: Gst.Message) -> None:
        loop.quit()

    bus.connect("message::error", on_error)
    bus.connect("message::eos", on_eos)

    def stop(_signum: int, _frame: object) -> None:
        loop.quit()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    result = pipeline.set_state(Gst.State.PLAYING)
    if result == Gst.StateChangeReturn.FAILURE:
        pipeline.set_state(Gst.State.NULL)
        print("Bluetooth mixer failed to enter PLAYING", file=sys.stderr, flush=True)
        return 1

    try:
        loop.run()
    finally:
        pipeline.set_state(Gst.State.NULL)
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-device", default="bluealsa")
    args = parser.parse_args(argv)
    return run(args.output_device)


if __name__ == "__main__":
    raise SystemExit(main())
