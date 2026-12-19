// Settings that keep the 3D scene cheap to draw on a phone: no shader is
// looked up or built again while the map runs.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import * as THREE from 'three';
import { tuneScene, setShadows, sendRange } from '../src/tune.js';

const box = () => new THREE.BoxGeometry(1, 1, 1);

test('see-through panes that write no depth are drawn in one pass', () => {
  const glass = new THREE.MeshStandardMaterial({ transparent: true, depthWrite: false, side: THREE.DoubleSide });
  const deep = new THREE.MeshStandardMaterial({ transparent: true, side: THREE.DoubleSide });
  const solid = new THREE.MeshStandardMaterial({ side: THREE.DoubleSide });
  const scene = new THREE.Scene();
  scene.add(new THREE.Mesh(box(), glass), new THREE.Mesh(box(), deep), new THREE.InstancedMesh(box(), solid, 3));
  tuneScene(scene);
  assert.equal(glass.forceSinglePass, true);
  assert.equal(deep.forceSinglePass, false);
  assert.equal(solid.forceSinglePass, false);
});

test('each instanced shadow caster gets a depth material of its own', () => {
  const m = new THREE.MeshStandardMaterial();
  const a = new THREE.InstancedMesh(box(), m, 2);
  const b = new THREE.InstancedMesh(box(), new THREE.MeshStandardMaterial(), 2);
  const single = new THREE.Mesh(box(), new THREE.MeshStandardMaterial());
  const quiet = new THREE.InstancedMesh(box(), new THREE.MeshStandardMaterial(), 2);
  a.castShadow = b.castShadow = single.castShadow = true;
  const scene = new THREE.Scene();
  scene.add(a, b, single, quiet);
  tuneScene(scene);
  assert.ok(a.customDepthMaterial?.isMeshDepthMaterial);
  assert.ok(b.customDepthMaterial?.isMeshDepthMaterial);
  assert.notEqual(a.customDepthMaterial, b.customDepthMaterial);
  assert.equal(single.customDepthMaterial, undefined);
  assert.equal(quiet.customDepthMaterial, undefined);
});

test('a material shared by instanced and single meshes is reported', () => {
  const shared = new THREE.MeshStandardMaterial();
  const own = new THREE.MeshStandardMaterial();
  const scene = new THREE.Scene();
  scene.add(new THREE.Mesh(box(), shared), new THREE.InstancedMesh(box(), shared, 2), new THREE.InstancedMesh(box(), own, 2));
  assert.deepEqual(tuneScene(scene), [shared]);
});

test('shadows switch off and on without changing any shader', () => {
  const sun = new THREE.DirectionalLight();
  sun.castShadow = true;
  const renderer = { shadowMap: { autoUpdate: true, needsUpdate: false } };
  setShadows(renderer, sun, false);
  assert.equal(sun.castShadow, true);
  assert.equal(sun.shadow.intensity, 0);
  assert.equal(renderer.shadowMap.autoUpdate, false);
  setShadows(renderer, sun, true);
  assert.equal(sun.castShadow, true);
  assert.equal(sun.shadow.intensity, 1);
  assert.equal(renderer.shadowMap.autoUpdate, true);
});

test('only the numbers in use are sent to the GPU', () => {
  const a = new THREE.InstancedBufferAttribute(new Float32Array(16 * 100), 16);
  const v = a.version;
  sendRange(a, 0, 3 * 16);
  sendRange(a, 40 * 16, 2 * 16);
  assert.deepEqual(a.updateRanges, [{ start: 0, count: 48 }, { start: 640, count: 32 }]);
  assert.ok(a.version > v);
});

test('nothing is sent when none is in use (WebGL would read a count of 0 as all)', () => {
  const a = new THREE.InstancedBufferAttribute(new Float32Array(16 * 100), 16);
  const v = a.version;
  sendRange(a, 0, 0);
  assert.deepEqual(a.updateRanges, []);
  assert.equal(a.version, v);
});
