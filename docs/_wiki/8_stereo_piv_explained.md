---
title: "Stereoscopic PIV: how stereo-PIV works, step by step"
group: Going further
summary: The complete stereoscopic particle image velocimetry procedure in eight drawings, from setting up the cameras to the 3D vector map with u, v and w.
description: "Stereoscopic PIV explained step by step with eight drawings: stereoscopic particle image velocimetry (stereo-PIV, 2D3C) from camera arrangement and Scheimpflug, light sheet, focusing on the calibration board, calibration images, recording, stereo calibration and disparity correction (self-calibration) to the reconstruction of u, v and w. Free to reuse (CC BY 4.0)."
keywords: stereoscopic piv stereoscopic particle image velocimetry stereo particle image velocimetry how stereo piv works explained tutorial illustrated step by step procedure workflow 2d3c three components out-of-plane velocity w scheimpflug camera arrangement forward scatter light sheet measurement plane calibration board charuco lens calibration stereo calibration disparity correction self-calibration reconstruction diagram drawing figure
og_image: /manual/assets/img/stereo-piv/workflow/stereo-piv-workflow-card.png
---
{%- assign img = '/manual/assets/img/stereo-piv/workflow/' -%}
**Stereoscopic PIV** — also written stereo-PIV, stereoscopic particle image velocimetry or stereo particle image velocimetry, and abbreviated 2D3C — measures **all three velocity components** in a light sheet: u and v in the plane of the sheet and w through it. It needs two cameras that look at the sheet from different directions. This page explains the whole procedure in eight drawings, from setting up the cameras to the 3D vector map. Steps 1–5 are the work at the rig, steps 6–8 happen in the software. The procedure is general; for the details in PIVlab, see the manual pages [Stereo-PIV: set-up and recording]({{ '/manual/pages/stereo-setup.html' | relative_url }}) (steps 1–5) and [Stereo-PIV analysis]({{ '/manual/pages/stereo-piv.html' | relative_url }}) (steps 6–8).

<div class="v3"><strong>PIVlab 3.14</strong> Stereo-PIV is not available in PIVlab 3.14.</div>

<figure>
  <a href="{{ img | append: 'stereo-piv-workflow-overview.png' | relative_url }}"><img src="{{ img | append: 'stereo-piv-workflow-overview.svg' | relative_url }}" width="1192" height="1592" alt="Overview of the stereoscopic PIV (stereo-PIV) procedure in eight drawings: 1 set up cameras and laser, 2 set the light sheet as the measurement plane, 3 board in the light sheet and focus both cameras, 4 record the calibration images, 5 record the seeded flow; then in the software: 6 stereo calibration onto a common grid, 7 disparity correction, 8 analysis of both cameras to u, v and w."></a>
  <figcaption>The whole procedure at a glance (click for the large image).</figcaption>
</figure>

## 1. Set up cameras and laser

<figure>
  <img src="{{ img | append: 'stereo-piv-step-1-cameras-and-laser.svg' | relative_url }}" width="560" height="340" loading="lazy" alt="Top views of two stereo-PIV camera arrangements. a) Both cameras on the same side of the light sheet, 30 to 90 degrees apart: the camera upstream of the laser sees darker backward scatter, the camera downstream brighter forward scatter. b) Cameras on opposite sides of the sheet, both downstream of the laser: both see forward scatter.">
</figure>

Both cameras look at the same part of the light sheet, but from different directions. The out-of-plane velocity w follows from the difference between their two views, so the **angle between the lines of sight** matters: 30° to 90° is good, a small angle makes w noisy. Two cameras that look at each other along one line can not measure w.

The particles are much brighter in **forward scatter**, i.e. for a camera downstream of the laser, than in backward scatter. With both cameras on the same side of the sheet, one of them usually sees backward scatter. Placing the cameras on **opposite sides** of the sheet, both downstream, gives both cameras forward scatter; the camera behind the board then needs a transparent board (or one printed mirrored on its back).

Because each camera looks at the sheet at an angle, a normal lens can not keep the whole sheet in focus. A **Scheimpflug adapter** tilts the lens against the sensor, so that the oblique plane is sharp everywhere.

## 2. Set the light sheet

<figure>
  <img src="{{ img | append: 'stereo-piv-step-2-light-sheet.svg' | relative_url }}" width="560" height="340" loading="lazy" alt="A laser with sheet optics spreads a green light sheet through a glass tank. The plane of the sheet is marked with a dashed outline; camera 1 (blue) and camera 2 (orange) look at it from the left and the right.">
</figure>

Switch the laser on and set the position and the thickness of the light sheet. **This plane is the measurement plane.**

With the laser on, the plane is **visible**, so the board can be slid into it in the next step.

## 3. Board in the light sheet: focus

<figure>
  <img src="{{ img | append: 'stereo-piv-step-3-board-in-sheet.svg' | relative_url }}" width="560" height="340" loading="lazy" alt="A ChArUco calibration board stands in the light sheet inside the tank. The fields of view of camera 1 and camera 2 are drawn as dashed outlines on the sheet plane; their overlap is shaded grey and the board fills it. Two thumbnails show the board sharp in both cameras.">
</figure>

Slide the board into the sheet and focus both cameras on it. With Scheimpflug adapters, adjust focus and tilt until the **whole board** is sharp in both images. In PIVlab the board is generated by the program (ChArUco board with a QR code that holds its dimensions), and the **Sharpness** overlay of the live image rates the focus in the left, centre and right third.

At the same time, aim the cameras so that their views **overlap as much as possible**: only the overlap can be measured by both cameras, so it is the measurement area, and the board should fill it.

## 4. Record the calibration images

<figure>
  <img src="{{ img | append: 'stereo-piv-step-4-calibration-images.svg' | relative_url }}" width="560" height="340" loading="lazy" alt="Two groups of calibration images. a) For the stereo calibration: the board still standing in the light sheet, one image from camera 1 and one from camera 2, recorded with the laser off. b) For the lens: the board is then moved and tilted in front of camera 1 into many positions, with thumbnails of the recorded images; the same is repeated for camera 2.">
</figure>

Two different sets of images are recorded with the same board, without touching the cameras or the lenses in between.

**For the stereo calibration, one image per camera.** The board is still in the sheet from step 3, so record it there right away, with both cameras and with the **laser off**, under normal lighting: the sheet only grazes the board and lights it badly. Both images must show the board in the same position, ideally recorded at the same moment.

**For the lens, many images per camera.** Now move the board through the whole image, at many positions and tilts, and record an image each time; repeat for the second camera. From these, the lens distortion and — with a Scheimpflug adapter — the tilt of the sensor are computed. No laser is needed for this, but the board must be seen through the same window and the same water as the measurement, because they bend the light too.

Then remove the board. **From now on nothing may move** — not the cameras, not the lenses, not the sheet.

## 5. Record the flow

<figure>
  <img src="{{ img | append: 'stereo-piv-step-5-record-the-flow.svg' | relative_url }}" width="560" height="340" loading="lazy" alt="The seeded flow in the light sheet inside the tank, seen by both cameras. Next to it, the recorded image pairs: camera 1 A and B, camera 2 A and B, all showing particles.">
</figure>

Seed the flow and record the image pairs. Camera 1 and camera 2 are triggered at the same moment as the laser, so the A image of camera 1 and the A image of camera 2 show the same particles at the same moment — step 7 needs that.

## 6. In the software: stereo calibration

<figure>
  <img src="{{ img | append: 'stereo-piv-step-6-stereo-calibration.svg' | relative_url }}" width="560" height="340" loading="lazy" alt="Stereo calibration: the board images of camera 1 and camera 2, each seen as a trapezoid, are mapped onto one common grid in the light sheet. On the grid, the views of both cameras overlap; the overlap becomes the region of interest and the board appears undistorted.">
</figure>

From the board corners in both board images, the stereo calibration computes where each camera is and how it looks at the board. Both camera images are then mapped onto **one common grid in the plane of the light sheet**: a point of the sheet lies at the same pixel in both cameras. The overlap of the two views becomes the region of interest, and the grid gives the scale (pixels to millimetres).

Run it before you take the rig apart: if the reprojection error comes out too large, everything is still standing and the board images can be repeated.

## 7. In the software: disparity correction

<figure>
  <img src="{{ img | append: 'stereo-piv-step-7-disparity-correction.svg' | relative_url }}" width="560" height="340" loading="lazy" alt="Top view of the disparity: the real light sheet is slightly offset and tilted against the board position used for the calibration. The rays of camera 1 and camera 2 to the same particle cross the board plane at two different points; their distance is the disparity. Correlating the A images of both cameras gives a disparity map that corrects both cameras.">
</figure>

The board is never exactly at the position of the light sheet. The calibration places every particle on the board plane, so each camera puts the same particle at a slightly different point: the **disparity**. Correlating the particle images of camera 1 with those of camera 2 (recorded at the same moment) measures this shift everywhere in the image. A smooth map fitted to it **corrects both cameras**, and it also tells where the light sheet really is and how it is tilted. This step is often called self-calibration.

This is why a small offset or tilt between the board and the sheet in step 4 does no harm: it is measured here and taken out.

## 8. In the software: from both cameras to u, v and w

<figure>
  <img src="{{ img | append: 'stereo-piv-step-8-analysis-u-v-w.svg' | relative_url }}" width="560" height="340" loading="lazy" alt="Analysis: the A and B images of each camera give a 2D vector field per camera. Both fields are combined automatically into the resulting 3D vector map, drawn as arrows above and below the measurement plane, with the axes X to the right, Y up in the image and Z toward camera 1.">
</figure>

Each camera is analysed with normal 2D PIV, with the same settings and on the corrected images. This last step is what turns two ordinary PIV measurements into stereoscopic particle image velocimetry. The two 2D vector fields differ, because each camera sees the out-of-plane motion from its own side. For every point, the two measured 2D displacements (four numbers) are combined into **one 3D vector**: u and v in the board plane (X to the right, Y up in the image) and w along Z, toward camera 1 (X, Y, Z right-handed). In PIVlab this combination happens automatically after the analysis, and again after each validation.

## Use these drawings

The drawings may be used freely, e.g. in lectures, theses and presentations, under the licence [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Please credit them as **"Drawings: PIVlab, www.pivlab.de, CC BY 4.0"**.

- Overview: [SVG]({{ img | append: 'stereo-piv-workflow-overview.svg' | relative_url }}) · [PNG]({{ img | append: 'stereo-piv-workflow-overview.png' | relative_url }})
{%- assign steps = "1-cameras-and-laser|2-light-sheet|3-board-in-sheet|4-calibration-images|5-record-the-flow|6-stereo-calibration|7-disparity-correction|8-analysis-u-v-w" | split: "|" %}
{%- for s in steps %}
- Step {{ forloop.index }}: [SVG]({{ img | append: 'stereo-piv-step-' | append: s | append: '.svg' | relative_url }}) · [PNG]({{ img | append: 'stereo-piv-step-' | append: s | append: '.png' | relative_url }})
{%- endfor %}

Try the procedure without any hardware: PIVlab's [3D flow and stereo-PIV simulator]({{ '/manual/pages/synthetic-images.html' | relative_url }}) creates images of two virtual cameras, including calibration boards. How PIVlab records and analyses stereo-PIV: [Stereo-PIV software]({{ '/wiki/7-stereo-piv/' | relative_url }}) and the manual pages [Stereo-PIV: set-up and recording]({{ '/manual/pages/stereo-setup.html' | relative_url }}), [Stereo acquisition]({{ '/manual/pages/capture.html#stereo' | relative_url }}) and [Stereo-PIV analysis]({{ '/manual/pages/stereo-piv.html' | relative_url }}).

<script type="application/ld+json">
[
{%- assign files = "workflow-overview|step-1-cameras-and-laser|step-2-light-sheet|step-3-board-in-sheet|step-4-calibration-images|step-5-record-the-flow|step-6-stereo-calibration|step-7-disparity-correction|step-8-analysis-u-v-w" | split: "|" %}
{%- for f in files %}
  {"@context": "https://schema.org", "@type": "ImageObject",
   "contentUrl": {{ img | append: 'stereo-piv-' | append: f | append: '.png' | absolute_url | jsonify }},
   "name": {{ 'Stereoscopic PIV (stereo-PIV) ' | append: f | replace: '-', ' ' | jsonify }},
   "license": "https://creativecommons.org/licenses/by/4.0/",
   "acquireLicensePage": {{ page.url | absolute_url | jsonify }},
   "creditText": "Drawings: PIVlab, www.pivlab.de, CC BY 4.0",
   "creator": {"@type": "Organization", "name": "PIVlab", "url": "https://www.pivlab.de/"},
   "copyrightNotice": "PIVlab, www.pivlab.de"}{% unless forloop.last %},{% endunless %}
{%- endfor %}
]
</script>
