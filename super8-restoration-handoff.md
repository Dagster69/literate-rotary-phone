# Super 8 restoration: handoff brief

Paste or attach this file in a new Claude Code session running **on the edit computer** (the one with the graphics card), with the four video files in the session's working folder.

## The job

Enhance four Super 8 film scans (colour, outdoor athletics meet, probably 1950s–60s). The goal is a clearly better-looking, deliverable film using GPU/AI tools that weren't available in the previous (cloud, CPU-only) session.

## Source files

| File | Resolution | Frame rate | Duration | Audio |
|---|---|---|---|---|
| Movie0001.MP4 | 1728×1296 (4:3) | 20 fps | 19.0 s | none |
| Movie0002.MP4 | 1728×1296 | 20 fps | 12.1 s | none |
| Movie0003.MP4 | 1728×1296 | 20 fps | 13.8 s | none |
| Movie0004.MP4 | 1728×1296 | 20 fps | 15.3 s | none |

All H.264, yuv420p, progressive. About 60 s in total.

**What the footage looks like:** soft focus, visible grain, a slight yellow-green tint (whites look off-white), crushed shadows, handheld shake, some brightness flicker, occasional dust specks. There are no black borders to crop (cropdetect found none).

## What was done already (CPU sample, Movie0001 only)

A sample was rendered with ffmpeg. The result was a **modest** improvement: steadier, cleaner whites and more natural colour, but no gain in detail. Use it as the baseline to beat.

```bash
# Pass 1: motion analysis
ffmpeg -i Movie0001.MP4 -vf vidstabdetect=shakiness=6:accuracy=12:result=t1.trf -f null -
```

```bash
# Pass 2: stabilise, deflicker, denoise, grade, sharpen, scale, 25 fps
ffmpeg -i Movie0001.MP4 -vf "vidstabtransform=input=t1.trf:smoothing=15:zoom=4:optzoom=0:interpol=bicubic,deflicker=size=5:mode=pm,hqdn3d=3:2:6:5,colorbalance=rs=0.02:gs=-0.03:bs=0.03:rm=0.02:gm=-0.04:bm=0.02:rh=0.0:gh=-0.02:bh=0.02,eq=contrast=1.06:brightness=0.01:saturation=1.08:gamma=1.05,unsharp=5:5:0.6:5:5:0.0,scale=1440:1080:flags=lanczos,fps=25,format=yuv420p" -c:v libx264 -crf 16 -preset slow -movflags +faststart Movie0001_enhanced_sample.mp4
```

Known weakness: `fps=25` repeats every 4th frame, so motion has a slight stutter.

## What to do on the GPU machine

1. **Check the hardware and tools first.** Find out which GPU and how much VRAM (`nvidia-smi`), check that ffmpeg (with libvidstab) and Python are installed, and check whether Topaz Video is installed and licensed. If it is, it's probably the best single tool for this and can be driven from the command line.
2. **Stabilise and grade first** (as above, or similar), but skip `hqdn3d` and `unsharp` and leave the frames at their original size. Let the AI steps handle noise and detail.
3. **Add detail with AI upscaling / restoration.** Use Real-ESRGAN (or Real-ESRGAN-ncnn-vulkan, or Topaz) to reach 1440×1080 or higher. Try a light model first, because heavy models make faces look waxy or painted. A video model like BasicVSR++ is worth trying for steadier results between frames.
4. **Interpolate the frame rate with RIFE**, 20 → 25 fps (UK standard) or 50 fps, instead of repeating frames. Check fast motion (runners, hurdles, the discus throw) for warping.
5. **Remove dust:** try a frame-to-frame median or the AI denoiser. Don't over-clean; some film character should stay.
6. **Make a before/after sample on one clip** (Movie0001) and show it before batch-processing everything.
7. **Finish:** process all four the same way, join them into one film with short crossfades (and an optional title card), then export as H.264 MP4 with yuv420p and `-movflags +faststart` so it plays on Macs and TVs. Run a delivery check before it goes to the client.

## Preferences

- Natural look that keeps the film character, not an over-processed "modern" look.
- 25 fps output for UK playback.
- Be straight about how much each step actually improves things; don't oversell.
- Show a sample before processing everything.
