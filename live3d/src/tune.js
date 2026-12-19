// Keeps the 3D scene cheap to draw on a phone. three.js looks a shader up
// again whenever a material's settings change between two draws, and builds
// a new one when the lights change; both cost a phone dearly, the second for
// a second or more. Nothing here changes how the scene looks.

import * as THREE from 'three';

/**
 * Once the scene is built:
 * - see-through panes that write no depth are drawn in one pass, not back
 *   faces then front faces (which three.js does by changing the material
 *   twice on every frame);
 * - each instanced shadow caster gets a depth material of its own, so the
 *   shadow pass doesn't switch one shared material between instanced and
 *   single meshes.
 * Returns the materials still shared by instanced and single meshes, which
 * cost the same switch; give those meshes a material each.
 */
export function tuneScene(scene) {
  const single = new Set(), instanced = new Set();
  scene.traverse((o) => {
    if (!o.isMesh) return;
    for (const m of [].concat(o.material)) {
      if (m.transparent && m.side === THREE.DoubleSide && !m.depthWrite) m.forceSinglePass = true;
      (o.isInstancedMesh ? instanced : single).add(m);
    }
    if (o.isInstancedMesh && o.castShadow && !o.customDepthMaterial) o.customDepthMaterial = new THREE.MeshDepthMaterial();
  });
  return [...instanced].filter((m) => single.has(m));
}

/**
 * The sun's shadows on or off. The light keeps casting, so no shader
 * changes: off, its shadow map isn't drawn any more and darkens nothing.
 */
export function setShadows(renderer, sun, on) {
  sun.shadow.intensity = on ? 1 : 0;
  renderer.shadowMap.autoUpdate = on;
}

/**
 * Sends [count] numbers of [attr] from [start] to the GPU on the next draw,
 * not the whole buffer (the trains keep room for many more than are near).
 * Nothing when [count] is 0: WebGL would read a count of 0 as "all".
 */
export function sendRange(attr, start, count) {
  if (count <= 0) return;
  attr.addUpdateRange(start, count);
  attr.needsUpdate = true;
}
