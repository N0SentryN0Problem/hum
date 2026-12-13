POLICE MODELS FOR STARFALL (OBJ + texture)

Files
  vaz2101.obj vaz2106.obj vaz2107.obj vaz2109.obj swat.obj rhino.obj heli.obj
      each file holds the body (<name>_body) and, for cars, the wheel (<name>_wheel_hi, <name>_wheel_lo).
      The wheel is built for the left side with the axle along Y, centred on 0,0,0.
  police_palette.png   the texture (colour swatches, the models use UV coordinates into it)
  police.mtl           for Blender (points at the texture)

Axes: X forward, Y left, Z up, 1 unit = 1 inch. Vehicle origin sits 24 units above the ground.
Not in the files (the script draws them): roof light lenses, door text, helicopter rotors, brake calipers.

To use them in the script
  1. Make a free GitHub repository and upload ALL of these files into it.
  2. Open police_palette.png on GitHub, click "Raw", copy the address and remove the file name,
     it looks like  https://raw.githubusercontent.com/YOURNAME/REPO/main/
  3. In nfs_police.txt set   local MODEL_BASE = "that address"
  4. Starfall must allow the URL (github raw is on the default list) and the permissions
     "Create custom mesh" and "Create material from URL".
  If anything fails the script prints a message and uses its built-in models instead.

To repaint: edit police_palette.png (each 16x16 square is one colour). Keep the size 512x512.

Vertex counts (distinct vertices in each .obj file: body + both wheel versions)
  vaz2101 7675, vaz2106 7395, vaz2107 7322, vaz2109 7124, swat 7598, rhino 7491, heli 5689  (all under 8000)
