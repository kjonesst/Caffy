"""Joins rendered frames into an H.264 video.

    Blender -b --factory-startup --python join.py -- <frames folder> <video.mp4>
"""
import glob, os, sys
import bpy

folder, video = sys.argv[sys.argv.index("--") + 1:]
files = sorted(os.path.basename(f) for f in glob.glob(os.path.join(folder, "[0-9][0-9][0-9][0-9].png")))
s = bpy.context.scene; r = s.render
im = bpy.data.images.load(os.path.join(folder, files[0])); r.resolution_x, r.resolution_y = im.size; r.resolution_percentage = 100
r.fps = 60; s.frame_start, s.frame_end = 1, len(files)
s.view_settings.view_transform = "Standard"
ed = s.sequence_editor_create(); strips = ed.strips if hasattr(ed, "strips") else ed.sequences
st = strips.new_image("frames", os.path.join(folder, files[0]), channel=1, frame_start=1, fit_method="ORIGINAL")
for f in files[1:]: st.elements.append(f)
st.frame_final_duration = len(files)
i = r.image_settings
if hasattr(i, "media_type"): i.media_type = "VIDEO"
i.file_format = "FFMPEG"; i.color_mode = "RGB"
f = r.ffmpeg; f.format = "MPEG4"; f.codec = "H264"; f.constant_rate_factor = "HIGH"; f.ffmpeg_preset = "GOOD"; f.gopsize = 60; f.audio_codec = "NONE"
r.use_file_extension = False; r.filepath = os.path.abspath(video)
bpy.ops.render.render(animation=True)
print("JOINED", len(files), "frames,", round(os.path.getsize(video) / 1e6, 1), "MB")
