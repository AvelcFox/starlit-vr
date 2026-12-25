// Stereoscopic Side-by-Side (SBS) Barrel Distortion Renderer for iPhone VR headsets
import * as THREE from "../vendor/three.module.min.js";

const VERT = /* glsl */ `
  varying vec2 vUv;
  void main() {
    vUv = uv;
    gl_Position = vec4(position.xy, 0.0, 1.0);
  }
`;

const FRAG = /* glsl */ `
  uniform sampler2D tEye;
  uniform float k1;
  uniform float k2;
  uniform float chroma;
  uniform float zoom;
  varying vec2 vUv;

  vec2 distort(vec2 p, float k1v, float k2v) {
    float r2 = dot(p, p);
    float f = 1.0 + k1v * r2 + k2v * r2 * r2;
    return p * f;
  }

  void main() {
    vec2 centered = (vUv - 0.5) * 2.0 / max(0.5, zoom);
    vec2 uvR = distort(centered, k1 + chroma, k2) * 0.5 + 0.5;
    vec2 uvG = distort(centered, k1, k2) * 0.5 + 0.5;
    vec2 uvB = distort(centered, k1 - chroma, k2) * 0.5 + 0.5;

    if (uvG.x < 0.0 || uvG.x > 1.0 || uvG.y < 0.0 || uvG.y > 1.0) {
      gl_FragColor = vec4(0.0, 0.0, 0.0, 1.0);
      return;
    }

    float r = (uvR.x >= 0.0 && uvR.x <= 1.0 && uvR.y >= 0.0 && uvR.y <= 1.0) ? texture2D(tEye, uvR).r : 0.0;
    float g = texture2D(tEye, uvG).g;
    float b = (uvB.x >= 0.0 && uvB.x <= 1.0 && uvB.y >= 0.0 && uvB.y <= 1.0) ? texture2D(tEye, uvB).b : 0.0;

    // Gentle rounded lens vignette matching Cardboard/BoboVR optics
    float vig = smoothstep(1.18, 0.84, length(centered));
    gl_FragColor = vec4(vec3(r, g, b) * vig, 1.0);
  }
`;

export class StereoRenderer {
  constructor(renderer) {
    this.renderer = renderer;
    this.ipd = 0.064; // meters (64 mm average)
    this.k1 = 0.22;
    this.k2 = 0.08;
    this.chroma = 0.008;
    this.zoom = 1.0;

    this.leftCam = new THREE.PerspectiveCamera();
    this.rightCam = new THREE.PerspectiveCamera();

    this.rtLeft = new THREE.WebGLRenderTarget(1024, 1024, {
      minFilter: THREE.LinearFilter,
      magFilter: THREE.LinearFilter,
      depthBuffer: true,
    });
    this.rtRight = new THREE.WebGLRenderTarget(1024, 1024, {
      minFilter: THREE.LinearFilter,
      magFilter: THREE.LinearFilter,
      depthBuffer: true,
    });

    this.quadScene = new THREE.Scene();
    this.quadCam = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1);
    this.material = new THREE.ShaderMaterial({
      uniforms: {
        tEye: { value: null },
        k1: { value: this.k1 },
        k2: { value: this.k2 },
        chroma: { value: this.chroma },
        zoom: { value: this.zoom },
      },
      vertexShader: VERT,
      fragmentShader: FRAG,
      depthTest: false,
      depthWrite: false,
    });
    const quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), this.material);
    this.quadScene.add(quad);
  }

  resize(width, height, pixelRatio) {
    const eyeW = Math.max(256, Math.floor((width * pixelRatio) / 2));
    const eyeH = Math.max(256, Math.floor(height * pixelRatio));
    this.rtLeft.setSize(eyeW, eyeH);
    this.rtRight.setSize(eyeW, eyeH);
  }

  render(scene, camera, width, height) {
    this.material.uniforms.k1.value = this.k1;
    this.material.uniforms.k2.value = this.k2;
    this.material.uniforms.chroma.value = this.chroma;
    this.material.uniforms.zoom.value = this.zoom;

    const halfW = width / 2;
    const aspect = halfW / Math.max(1, height);

    // Build stereo eye poses from main camera
    camera.updateMatrixWorld(true);
    const rightVec = new THREE.Vector3(1, 0, 0).applyQuaternion(camera.quaternion);
    const halfIpd = this.ipd * 0.5;

    for (const [cam, sign] of [
      [this.leftCam, -1],
      [this.rightCam, 1],
    ]) {
      cam.fov = camera.fov;
      cam.near = camera.near;
      cam.far = camera.far;
      cam.aspect = aspect;
      cam.position.copy(camera.position).addScaledVector(rightVec, halfIpd * sign);
      cam.quaternion.copy(camera.quaternion);
      cam.updateProjectionMatrix();
    }

    // Render left & right eyes into offscreen targets
    this.renderer.setScissorTest(false);
    this.renderer.setRenderTarget(this.rtLeft);
    this.renderer.clear();
    this.renderer.render(scene, this.leftCam);

    this.renderer.setRenderTarget(this.rtRight);
    this.renderer.clear();
    this.renderer.render(scene, this.rightCam);

    // Composite both eyes with barrel distortion onto screen
    this.renderer.setRenderTarget(null);
    this.renderer.setScissorTest(true);
    this.renderer.clear();

    // Left eye viewport
    this.material.uniforms.tEye.value = this.rtLeft.texture;
    this.renderer.setViewport(0, 0, halfW, height);
    this.renderer.setScissor(0, 0, halfW, height);
    this.renderer.render(this.quadScene, this.quadCam);

    // Right eye viewport
    this.material.uniforms.tEye.value = this.rtRight.texture;
    this.renderer.setViewport(halfW, 0, halfW, height);
    this.renderer.setScissor(halfW, 0, halfW, height);
    this.renderer.render(this.quadScene, this.quadCam);

    this.renderer.setScissorTest(false);
    this.renderer.setViewport(0, 0, width, height);
  }
}
