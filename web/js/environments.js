// Three handcrafted cozy 3D VR environments with live animations & Ambilight support
import * as THREE from "../vendor/three.module.min.js";

function makeWoodTexture(base = "#3a2518", grain = "#24160e", lines = 16) {
  const c = document.createElement("canvas");
  c.width = 512;
  c.height = 512;
  const ctx = c.getContext("2d");
  ctx.fillStyle = base;
  ctx.fillRect(0, 0, 512, 512);
  const plankH = 512 / lines;
  for (let i = 0; i < lines; i++) {
    const y = i * plankH;
    const shade = (Math.random() - 0.5) * 18;
    ctx.fillStyle = `rgba(${shade > 0 ? 255 : 0},${shade > 0 ? 200 : 0},${shade > 0 ? 150 : 0},${Math.abs(shade) / 255})`;
    ctx.fillRect(0, y, 512, plankH);
    ctx.strokeStyle = grain;
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(0, y);
    ctx.lineTo(512, y);
    ctx.stroke();
    // subtle wood fibers
    ctx.lineWidth = 1;
    ctx.globalAlpha = 0.28;
    for (let g = 0; g < 6; g++) {
      ctx.beginPath();
      const gy = y + Math.random() * plankH;
      ctx.moveTo(0, gy);
      ctx.bezierCurveTo(170, gy + (Math.random() - 0.5) * 8, 340, gy + (Math.random() - 0.5) * 8, 512, gy);
      ctx.stroke();
    }
    ctx.globalAlpha = 1;
  }
  const tex = new THREE.CanvasTexture(c);
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(3, 3);
  return tex;
}

function makeStarfield(count = 1100, radius = 48, colors = ["#ffffff", "#d8d4ff", "#a9fff4", "#ffe4c4"]) {
  const geo = new THREE.BufferGeometry();
  const pos = new Float32Array(count * 3);
  const col = new Float32Array(count * 3);
  const tmpColor = new THREE.Color();

  for (let i = 0; i < count; i++) {
    const u = Math.random();
    const v = Math.random();
    const theta = u * Math.PI * 2;
    const phi = Math.acos(2 * v - 1);
    const r = radius * (0.85 + Math.random() * 0.2);
    pos[i * 3] = r * Math.sin(phi) * Math.cos(theta);
    pos[i * 3 + 1] = Math.abs(r * Math.cos(phi)) * 0.92 + 0.5;
    pos[i * 3 + 2] = r * Math.sin(phi) * Math.sin(theta);

    tmpColor.set(colors[Math.floor(Math.random() * colors.length)]);
    const dim = 0.45 + Math.random() * 0.55;
    col[i * 3] = tmpColor.r * dim;
    col[i * 3 + 1] = tmpColor.g * dim;
    col[i * 3 + 2] = tmpColor.b * dim;
  }

  geo.setAttribute("position", new THREE.BufferAttribute(pos, 3));
  geo.setAttribute("color", new THREE.BufferAttribute(col, 3));
  const mat = new THREE.PointsMaterial({
    size: 0.22,
    vertexColors: true,
    transparent: true,
    opacity: 0.92,
    depthWrite: false,
  });
  return new THREE.Points(geo, mat);
}

function buildCabin() {
  const group = new THREE.Group();
  const woodFloorTex = makeWoodTexture("#3c2618", "#1f120a", 14);
  const woodWallTex = makeWoodTexture("#2f1f16", "#1a110b", 12);
  woodWallTex.repeat.set(2, 2);

  // Night sky backdrop outside panoramic window
  const skyGeo = new THREE.SphereGeometry(52, 24, 18);
  const skyMat = new THREE.ShaderMaterial({
    side: THREE.BackSide,
    uniforms: {
      uTop: { value: new THREE.Color("#060a1c") },
      uMid: { value: new THREE.Color("#141b3d") },
      uHorizon: { value: new THREE.Color("#21324d") },
    },
    vertexShader: `varying vec3 vP; void main(){ vP = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }`,
    fragmentShader: `
      uniform vec3 uTop, uMid, uHorizon;
      varying vec3 vP;
      void main() {
        float h = clamp(vP.y, 0.0, 1.0);
        vec3 col = mix(uHorizon, uMid, smoothstep(0.0, 0.35, h));
        col = mix(col, uTop, smoothstep(0.28, 0.9, h));
        gl_FragColor = vec4(col, 1.0);
      }
    `,
    depthWrite: false,
  });
  group.add(new THREE.Mesh(skyGeo, skyMat));
  group.add(makeStarfield(650, 46));

  // Moon + soft halo outside window
  const moon = new THREE.Mesh(
    new THREE.SphereGeometry(1.5, 24, 24),
    new THREE.MeshBasicMaterial({ color: "#fff5dc" })
  );
  moon.position.set(11, 10.5, -34);
  group.add(moon);
  const halo = new THREE.Mesh(
    new THREE.SphereGeometry(3.2, 24, 24),
    new THREE.MeshBasicMaterial({ color: "#9eb8ff", transparent: true, opacity: 0.14, depthWrite: false })
  );
  halo.position.copy(moon.position);
  group.add(halo);

  // Moonlit lake outside
  const lakeMat = new THREE.ShaderMaterial({
    uniforms: { uTime: { value: 0 } },
    vertexShader: `varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }`,
    fragmentShader: `
      uniform float uTime;
      varying vec2 vUv;
      void main() {
        float wave = sin(vUv.y * 90.0 + uTime * 1.4) * 0.5 + cos(vUv.x * 40.0 - uTime * 0.9) * 0.5;
        vec3 deep = vec3(0.04, 0.08, 0.17);
        vec3 glow = vec3(0.28, 0.38, 0.58);
        float moonPath = exp(-pow((vUv.x - 0.63) * 11.0, 2.0)) * (0.45 + 0.55 * wave);
        vec3 col = mix(deep, glow, clamp(moonPath * 0.72 + (1.0 - vUv.y) * 0.18, 0.0, 1.0));
        gl_FragColor = vec4(col, 1.0);
      }
    `,
  });
  const lake = new THREE.Mesh(new THREE.PlaneGeometry(76, 36), lakeMat);
  lake.rotation.x = -Math.PI / 2;
  lake.position.set(0, -0.35, -26);
  group.add(lake);

  // Pine silhouettes along the far lake shore
  const treeMat = new THREE.MeshBasicMaterial({ color: "#0b1322" });
  for (let i = 0; i < 34; i++) {
    const x = -28 + i * 1.7 + (Math.random() - 0.5) * 0.8;
    const z = -22 - Math.random() * 14;
    const h = 3.2 + Math.random() * 4.5;
    const pine = new THREE.Mesh(new THREE.ConeGeometry(0.95 + Math.random() * 0.55, h, 7), treeMat);
    pine.position.set(x, h * 0.5 - 0.4, z);
    group.add(pine);
  }

  // Cabin Floor
  const floorMat = new THREE.MeshStandardMaterial({ map: woodFloorTex, roughness: 0.78, metalness: 0.05 });
  const floor = new THREE.Mesh(new THREE.PlaneGeometry(14, 15), floorMat);
  floor.rotation.x = -Math.PI / 2;
  floor.position.set(0, 0, -1.5);
  group.add(floor);

  // Cozy Rug
  const rug = new THREE.Mesh(
    new THREE.PlaneGeometry(5.6, 4.2),
    new THREE.MeshStandardMaterial({ color: "#3d2630", roughness: 0.96, metalness: 0 })
  );
  rug.rotation.x = -Math.PI / 2;
  rug.position.set(0, 0.015, -2.1);
  group.add(rug);

  // Side walls (open panoramic front window at z = -8.5!)
  const wallMat = new THREE.MeshStandardMaterial({ map: woodWallTex, roughness: 0.85, metalness: 0.02 });
  const leftWall = new THREE.Mesh(new THREE.BoxGeometry(0.35, 5.4, 14), wallMat);
  leftWall.position.set(-6.9, 2.7, -1.5);
  group.add(leftWall);

  const rightWall = new THREE.Mesh(new THREE.BoxGeometry(0.35, 5.4, 14), wallMat);
  rightWall.position.set(6.9, 2.7, -1.5);
  group.add(rightWall);

  const backWall = new THREE.Mesh(new THREE.BoxGeometry(14.2, 5.4, 0.35), wallMat);
  backWall.position.set(0, 2.7, 5.3);
  group.add(backWall);

  // Lower window sill wall in front
  const frontSill = new THREE.Mesh(new THREE.BoxGeometry(14.2, 0.95, 0.4), wallMat);
  frontSill.position.set(0, 0.475, -8.3);
  group.add(frontSill);

  // Panoramic window mullions
  const beamMat = new THREE.MeshStandardMaterial({ color: "#23160f", roughness: 0.8 });
  [-6.8, -3.4, 0, 3.4, 6.8].forEach((x) => {
    const post = new THREE.Mesh(new THREE.BoxGeometry(0.22, 5.4, 0.24), beamMat);
    post.position.set(x, 2.7, -8.25);
    group.add(post);
  });

  // Ceiling & warm beams
  const ceiling = new THREE.Mesh(new THREE.BoxGeometry(14.4, 0.3, 14.5), beamMat);
  ceiling.position.set(0, 5.35, -1.5);
  group.add(ceiling);
  for (let z = -7; z <= 4; z += 2.7) {
    const b = new THREE.Mesh(new THREE.BoxGeometry(14.1, 0.24, 0.22), beamMat);
    b.position.set(0, 5.1, z);
    group.add(b);
  }

  // Warm fairy lights draped across front & side ceiling beams
  const fairyBulbs = [];
  for (let i = 0; i < 18; i++) {
    const t = i / 17;
    const x = -6.2 + t * 12.4;
    const y = 4.92 - Math.sin(t * Math.PI) * 0.28;
    const bulb = new THREE.Mesh(
      new THREE.SphereGeometry(0.055, 8, 8),
      new THREE.MeshBasicMaterial({ color: i % 3 === 0 ? "#ffd89b" : "#ffbe73" })
    );
    bulb.position.set(x, y, -7.85);
    group.add(bulb);
    fairyBulbs.push(bulb);
  }

  // Stone Fireplace on left wall
  const stoneMat = new THREE.MeshStandardMaterial({ color: "#32353d", roughness: 0.92 });
  const hearth = new THREE.Mesh(new THREE.BoxGeometry(1.4, 0.35, 2.4), stoneMat);
  hearth.position.set(-6.15, 0.17, -3.4);
  group.add(hearth);
  const chimney = new THREE.Mesh(new THREE.BoxGeometry(1.15, 4.9, 1.9), stoneMat);
  chimney.position.set(-6.25, 2.8, -3.4);
  group.add(chimney);
  const firebox = new THREE.Mesh(
    new THREE.BoxGeometry(0.55, 1.0, 1.15),
    new THREE.MeshBasicMaterial({ color: "#140b08" })
  );
  firebox.position.set(-5.78, 0.85, -3.4);
  group.add(firebox);

  // Flame cones & glowing ember light
  const flames = [];
  const flameColors = ["#ff7a22", "#ffae42", "#ffe28a"];
  for (let i = 0; i < 5; i++) {
    const f = new THREE.Mesh(
      new THREE.ConeGeometry(0.14 + Math.random() * 0.08, 0.55 + Math.random() * 0.25, 7),
      new THREE.MeshBasicMaterial({ color: flameColors[i % flameColors.length], transparent: true, opacity: 0.92 })
    );
    f.position.set(-5.55, 0.72, -3.4 + (i - 2) * 0.18);
    group.add(f);
    flames.push({ mesh: f, phase: Math.random() * Math.PI * 2, baseY: f.position.y });
  }
  const fireLight = new THREE.PointLight("#ff8a3d", 14, 15, 1.7);
  fireLight.position.set(-4.85, 1.25, -3.4);
  group.add(fireLight);

  // Warm right-side reading lamp
  const lampStem = new THREE.Mesh(
    new THREE.CylinderGeometry(0.03, 0.04, 1.85, 8),
    new THREE.MeshStandardMaterial({ color: "#2c241d", roughness: 0.6 })
  );
  lampStem.position.set(4.5, 0.92, -3.6);
  group.add(lampStem);
  const lampShade = new THREE.Mesh(
    new THREE.CylinderGeometry(0.22, 0.34, 0.42, 14, 1, true),
    new THREE.MeshBasicMaterial({ color: "#ffd59d", side: THREE.DoubleSide })
  );
  lampShade.position.set(4.5, 1.88, -3.6);
  group.add(lampShade);
  const lampLight = new THREE.PointLight("#ffbe76", 7, 11, 1.8);
  lampLight.position.set(4.5, 1.75, -3.6);
  group.add(lampLight);

  // Low wooden coffee table + cozy mug
  const tableTop = new THREE.Mesh(
    new THREE.BoxGeometry(2.1, 0.1, 1.0),
    new THREE.MeshStandardMaterial({ color: "#3d2618", roughness: 0.65 })
  );
  tableTop.position.set(0, 0.56, -2.1);
  group.add(tableTop);
  [[-0.85, -2.45], [0.85, -2.45], [-0.85, -1.75], [0.85, -1.75]].forEach(([x, z]) => {
    const leg = new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.56, 0.1), beamMat);
    leg.position.set(x, 0.28, z);
    group.add(leg);
  });
  const mug = new THREE.Mesh(
    new THREE.CylinderGeometry(0.07, 0.06, 0.13, 12),
    new THREE.MeshStandardMaterial({ color: "#d8dee9", roughness: 0.35 })
  );
  mug.position.set(0.55, 0.675, -1.95);
  group.add(mug);

  // Floating dust motes / cozy embers
  const moteCount = 90;
  const moteGeo = new THREE.BufferGeometry();
  const motePos = new Float32Array(moteCount * 3);
  for (let i = 0; i < moteCount; i++) {
    motePos[i * 3] = (Math.random() - 0.5) * 11;
    motePos[i * 3 + 1] = 0.4 + Math.random() * 4.2;
    motePos[i * 3 + 2] = -7.2 + Math.random() * 9.5;
  }
  moteGeo.setAttribute("position", new THREE.BufferAttribute(motePos, 3));
  const motes = new THREE.Points(
    moteGeo,
    new THREE.PointsMaterial({ color: "#ffd8a6", size: 0.055, transparent: true, opacity: 0.55, depthWrite: false })
  );
  group.add(motes);

  // Ambient + Ambilight bounce light
  const ambient = new THREE.AmbientLight("#272b42", 1.15);
  group.add(ambient);

  const ambilight = new THREE.PointLight("#9b72ff", 10, 18, 1.5);
  ambilight.position.set(0, 2.5, -5.0);
  group.add(ambilight);

  return {
    name: "cabin",
    group,
    dimmableLights: [
      { light: fireLight, base: 14 },
      { light: lampLight, base: 7 },
      { light: ambient, base: 1.15 },
    ],
    ambilight,
    update(t, roomLight = 0.7) {
      lakeMat.uniforms.uTime.value = t;
      const flicker = 0.85 + Math.sin(t * 7.3) * 0.09 + Math.cos(t * 13.1) * 0.06;
      fireLight.intensity = 14 * roomLight * flicker;
      lampLight.intensity = 7 * roomLight;
      ambient.intensity = 0.28 + 0.95 * roomLight;

      for (const f of flames) {
        const s = 0.82 + 0.28 * Math.sin(t * 8.2 + f.phase);
        f.mesh.scale.set(0.9 + 0.1 * Math.cos(t * 9.4 + f.phase), s, 1);
        f.mesh.position.y = f.baseY + (s - 1) * 0.18;
      }

      fairyBulbs.forEach((b, i) => {
        b.material.opacity = 0.72 + 0.28 * Math.sin(t * 1.6 + i * 0.7);
      });

      const arr = motes.geometry.attributes.position.array;
      for (let i = 0; i < moteCount; i++) {
        arr[i * 3 + 1] += Math.sin(t * 0.5 + i) * 0.0012;
        if (arr[i * 3 + 1] > 4.6) arr[i * 3 + 1] = 0.4;
      }
      motes.geometry.attributes.position.needsUpdate = true;
    },
  };
}

function buildStarlit() {
  const group = new THREE.Group();

  // Deep cosmic sky dome
  const skyMat = new THREE.ShaderMaterial({
    side: THREE.BackSide,
    uniforms: {
      uTop: { value: new THREE.Color("#050614") },
      uMid: { value: new THREE.Color("#140f30") },
      uHorizon: { value: new THREE.Color("#10273b") },
    },
    vertexShader: `varying vec3 vP; void main(){ vP = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }`,
    fragmentShader: `
      uniform vec3 uTop, uMid, uHorizon;
      varying vec3 vP;
      void main() {
        float h = clamp(vP.y * 0.8 + 0.2, 0.0, 1.0);
        vec3 col = mix(uHorizon, uMid, smoothstep(0.0, 0.45, h));
        col = mix(col, uTop, smoothstep(0.35, 0.95, h));
        gl_FragColor = vec4(col, 1.0);
      }
    `,
    depthWrite: false,
  });
  group.add(new THREE.Mesh(new THREE.SphereGeometry(62, 28, 18), skyMat));
  group.add(makeStarfield(1400, 56));

  // Aurora ribbons shader
  const auroraMat = new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    side: THREE.DoubleSide,
    blending: THREE.AdditiveBlending,
    uniforms: { uTime: { value: 0 } },
    vertexShader: `
      uniform float uTime;
      varying vec2 vUv;
      void main() {
        vUv = uv;
        vec3 p = position;
        p.z += sin(p.x * 0.22 + uTime * 0.55) * 1.8;
        p.y += cos(p.x * 0.14 - uTime * 0.35) * 0.7;
        gl_Position = projectionMatrix * modelViewMatrix * vec4(p, 1.0);
      }
    `,
    fragmentShader: `
      uniform float uTime;
      varying vec2 vUv;
      void main() {
        float wave = 0.5 + 0.5 * sin(vUv.x * 16.0 + uTime * 0.8);
        float vertical = sin(vUv.y * 3.14159);
        float fadeX = smoothstep(0.0, 0.16, vUv.x) * smoothstep(1.0, 0.84, vUv.x);
        vec3 c1 = vec3(0.61, 0.45, 1.0);
        vec3 c2 = vec3(0.22, 0.90, 0.82);
        vec3 col = mix(c1, c2, wave);
        gl_FragColor = vec4(col, vertical * fadeX * (0.28 + 0.18 * wave));
      }
    `,
  });
  const aurora = new THREE.Mesh(new THREE.PlaneGeometry(46, 8, 48, 8), auroraMat);
  aurora.position.set(0, 12.5, -24);
  aurora.rotation.x = 0.24;
  group.add(aurora);

  // Ringed gas giant planet on left horizon
  const planet = new THREE.Mesh(
    new THREE.SphereGeometry(5.2, 32, 24),
    new THREE.MeshStandardMaterial({ color: "#4e3d7a", roughness: 0.75, metalness: 0.08 })
  );
  planet.position.set(-18, 8.5, -34);
  group.add(planet);
  const ring = new THREE.Mesh(
    new THREE.RingGeometry(6.8, 10.6, 64),
    new THREE.MeshBasicMaterial({ color: "#76d7e4", side: THREE.DoubleSide, transparent: true, opacity: 0.28 })
  );
  ring.position.copy(planet.position);
  ring.rotation.x = Math.PI * 0.42;
  ring.rotation.y = 0.25;
  group.add(ring);

  // Shooting meteors
  const meteors = [];
  for (let i = 0; i < 4; i++) {
    const m = new THREE.Mesh(
      new THREE.CylinderGeometry(0.02, 0.07, 2.8, 6),
      new THREE.MeshBasicMaterial({ color: "#c9fff8", transparent: true, opacity: 0.75 })
    );
    m.rotation.z = Math.PI * 0.36;
    m.visible = false;
    group.add(m);
    meteors.push({ mesh: m, timer: i * 2.7 + 1.0, active: false, progress: 0, start: new THREE.Vector3() });
  }

  // Floating glass observatory platform
  const deck = new THREE.Mesh(
    new THREE.CylinderGeometry(6.5, 6.8, 0.24, 48),
    new THREE.MeshStandardMaterial({ color: "#0d1224", roughness: 0.24, metalness: 0.65 })
  );
  deck.position.set(0, -0.12, -1.6);
  group.add(deck);

  const rim1 = new THREE.Mesh(
    new THREE.RingGeometry(6.2, 6.32, 64),
    new THREE.MeshBasicMaterial({ color: "#39e5d1", side: THREE.DoubleSide, transparent: true, opacity: 0.55 })
  );
  rim1.rotation.x = -Math.PI / 2;
  rim1.position.set(0, 0.015, -1.6);
  group.add(rim1);

  const rim2 = new THREE.Mesh(
    new THREE.RingGeometry(3.8, 3.86, 64),
    new THREE.MeshBasicMaterial({ color: "#9b72ff", side: THREE.DoubleSide, transparent: true, opacity: 0.35 })
  );
  rim2.rotation.x = -Math.PI / 2;
  rim2.position.set(0, 0.018, -1.6);
  group.add(rim2);

  // Subtle warm amber lounge lantern beside user
  const lantern = new THREE.Mesh(
    new THREE.SphereGeometry(0.18, 16, 16),
    new THREE.MeshBasicMaterial({ color: "#ffbf7d" })
  );
  lantern.position.set(2.4, 0.62, -1.8);
  group.add(lantern);
  const lanternLight = new THREE.PointLight("#ffae66", 6, 9, 1.8);
  lanternLight.position.copy(lantern.position);
  group.add(lanternLight);

  const ambient = new THREE.AmbientLight("#322c5c", 1.25);
  group.add(ambient);

  const ambilight = new THREE.PointLight("#39e5d1", 12, 20, 1.4);
  ambilight.position.set(0, 2.5, -5.0);
  group.add(ambilight);

  return {
    name: "starlit",
    group,
    ambilight,
    update(t, roomLight = 0.7) {
      auroraMat.uniforms.uTime.value = t;
      planet.rotation.y = t * 0.03;
      ambient.intensity = 0.35 + 0.95 * roomLight;
      lanternLight.intensity = 6 * roomLight;

      for (const m of meteors) {
        if (!m.active) {
          m.timer -= 0.016;
          if (m.timer <= 0) {
            m.active = true;
            m.progress = 0;
            m.start.set(-22 + Math.random() * 24, 15 + Math.random() * 10, -28 - Math.random() * 14);
            m.mesh.visible = true;
          }
        } else {
          m.progress += 0.016;
          const p = m.progress;
          m.mesh.position.set(m.start.x + p * 18, m.start.y - p * 8.5, m.start.z);
          m.mesh.material.opacity = Math.max(0, 0.85 * (1 - p / 1.1));
          if (p > 1.1) {
            m.active = false;
            m.mesh.visible = false;
            m.timer = 3.5 + Math.random() * 6.5;
          }
        }
      }
    },
  };
}

function buildVoid() {
  const group = new THREE.Group();

  const floor = new THREE.Mesh(
    new THREE.CircleGeometry(18, 64),
    new THREE.MeshStandardMaterial({ color: "#08090f", roughness: 0.32, metalness: 0.55 })
  );
  floor.rotation.x = -Math.PI / 2;
  floor.position.set(0, 0, -2);
  group.add(floor);

  const horizonRing = new THREE.Mesh(
    new THREE.RingGeometry(11.8, 11.95, 72),
    new THREE.MeshBasicMaterial({ color: "#9b72ff", side: THREE.DoubleSide, transparent: true, opacity: 0.25 })
  );
  horizonRing.rotation.x = -Math.PI / 2;
  horizonRing.position.set(0, 0.02, -2);
  group.add(horizonRing);

  const ambient = new THREE.AmbientLight("#151722", 0.5);
  group.add(ambient);

  const ambilight = new THREE.PointLight("#9b72ff", 14, 24, 1.35);
  ambilight.position.set(0, 2.5, -5.0);
  group.add(ambilight);

  return {
    name: "void",
    group,
    ambilight,
    update(t, roomLight = 0.7) {
      horizonRing.material.opacity = (0.14 + 0.1 * Math.sin(t * 1.1)) * Math.max(0.25, roomLight);
      ambient.intensity = 0.2 + 0.55 * roomLight;
    },
  };
}

export function createEnvironments() {
  return {
    cabin: buildCabin(),
    starlit: buildStarlit(),
    void: buildVoid(),
  };
}
