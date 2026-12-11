<script setup>
// 3D 版吉祥物：用 three.js 渲染「派大星 & 海绵宝宝」陶偶模型，替换登录页原五角星 SVG。
// 设计要点：
// - 模型为无材质/无法线的"白模"GLB：加载后补算法线，并赋暖色陶偶材质 + 三点布光，
//   呈现奶油手办质感，与登录卡片的粉色系风格保持一致
// - 模型缓慢自转 + 沿用全局 .mascot 上下浮动动画；mood 变化时保留 woobble 弹跳反馈
// - three.js 走动态 import（不进首屏主包），WebGL 不可用或模型加载失败时
//   自动降级为原 SVG 吉祥物（Mascot.vue），保证任何环境都能正常显示
// - 性能：DPR 上限 2、切后台/滚出视口时暂停渲染循环、卸载时完整释放资源
import { ref, onMounted, onBeforeUnmount } from 'vue'
import Mascot from './Mascot.vue'

const props = defineProps({
  mood: { type: String, default: 'smile' },     // 与原 Mascot 一致：smile | big | sad
  variant: { type: String, default: 'login' }   // 降级 SVG 用的变体色
})

const host = ref(null)      // WebGL canvas 挂载点
const failed = ref(false)   // true 时降级为 SVG 吉祥物

let renderer = null
let mesh = null
let raf = 0
let disposed = false
let inView = true
let resizeOb = null
let intersectOb = null

onMounted(async () => {
  try {
    // WebGL 能力检测（老浏览器 / 关闭硬件加速的环境直接降级）
    const testGl =
      document.createElement('canvas').getContext('webgl2') ||
      document.createElement('canvas').getContext('webgl')
    if (!testGl) throw new Error('WebGL unavailable')

    // 动态加载 three，避免撑大首屏主包
    const THREE = await import('three')
    const { GLTFLoader } = await import('three/addons/loaders/GLTFLoader.js')

    renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true })
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2))
    renderer.outputColorSpace = THREE.SRGBColorSpace
    const el = renderer.domElement
    el.style.width = '100%'
    el.style.height = '100%'
    el.style.display = 'block'
    host.value.appendChild(el)

    const scene = new THREE.Scene()
    const camera = new THREE.PerspectiveCamera(35, 1, 0.1, 50)

    // 柔和棚拍布光：粉紫环境光 + 白色主光 + 粉色补光
    scene.add(new THREE.HemisphereLight(0xfff1f5, 0xe6d6ff, 1.5))
    const key = new THREE.DirectionalLight(0xffffff, 2.6)
    key.position.set(1.8, 2.6, 2.2)
    scene.add(key)
    const fill = new THREE.DirectionalLight(0xffd9ec, 1.0)
    fill.position.set(-2.2, 0.9, -1.6)
    scene.add(fill)

    // 加载模型（放 public/models，随静态资源直接下发）
    const gltf = await new GLTFLoader().loadAsync(
      (import.meta.env.BASE_URL || '/') + 'models/login-mascot.glb'
    )

    // 模型只有 POSITION 属性：补法线，赋暖色陶偶材质
    const clayMat = new THREE.MeshStandardMaterial({
      color: 0xffdcc4,
      roughness: 0.55,
      metalness: 0.04
    })
    gltf.scene.traverse((o) => {
      if (o.isMesh) {
        o.geometry.computeVertexNormals()
        o.material = clayMat
      }
    })

    // 居中 + 归一化（原始包围盒约 0.98 × 0.92 × 0.50，底面在 y=0）
    const box = new THREE.Box3().setFromObject(gltf.scene)
    const size = box.getSize(new THREE.Vector3())
    const center = box.getCenter(new THREE.Vector3())
    const s = 1 / Math.max(size.x, size.y)
    gltf.scene.scale.setScalar(s)
    gltf.scene.position.set(-center.x * s, -box.min.y * s, -center.z * s)
    const holder = new THREE.Group()
    holder.add(gltf.scene)
    scene.add(holder)
    mesh = holder

    camera.position.set(0, 0.70, 1.85)
    camera.lookAt(0, 0.44, 0)

    // 槽位自适应（正方形 116px，与原 SVG 同尺寸）
    const fit = () => {
      const w = host.value?.clientWidth || 116
      const h = host.value?.clientHeight || 116
      renderer.setSize(w, h, false)
      camera.aspect = w / h
      camera.updateProjectionMatrix()
    }
    fit()
    resizeOb = new ResizeObserver(fit)
    if (host.value) resizeOb.observe(host.value)

    // 滚出视口时暂停渲染
    intersectOb = new IntersectionObserver((es) => {
      inView = es[0]?.isIntersecting !== false
    })
    if (host.value) intersectOb.observe(host.value)

    // 渲染循环：自转 + 渲染（切后台/离屏自动跳过）
    const tick = (t) => {
      raf = requestAnimationFrame(tick)
      if (disposed || document.hidden || !inView) return
      if (mesh) mesh.rotation.y = t * 0.0004
      renderer.render(scene, camera)
    }
    raf = requestAnimationFrame(tick)
  } catch (e) {
    // 任何一步失败都退回原 SVG，绝不阻塞登录页
    failed.value = true
  }
})

onBeforeUnmount(() => {
  disposed = true
  cancelAnimationFrame(raf)
  resizeOb?.disconnect()
  intersectOb?.disconnect()
  if (renderer) {
    renderer.dispose()
    renderer.domElement?.remove()
    renderer = null
  }
  mesh = null
})
</script>

<template>
  <div class="mascot mascot3d" :class="'mood-' + mood">
    <Mascot v-if="failed" :variant="variant" :mood="mood" />
    <div v-else ref="host" class="gl-host" aria-hidden="true"></div>
  </div>
</template>

<style scoped>
.gl-host { width: 116px; height: 116px; margin: 0 auto; position: relative; }
/* 底部柔和椭圆阴影，营造"手办摆件"的落地感 */
.gl-host::after {
  content: "";
  position: absolute;
  left: 50%;
  bottom: 2px;
  width: 64px;
  height: 12px;
  transform: translateX(-50%);
  background: radial-gradient(ellipse at center, rgba(106, 76, 160, .18), transparent 70%);
  border-radius: 50%;
}
/* mood 变化时的弹跳反馈，与原吉祥物手感一致 */
.mascot3d.mood-sad .gl-host,
.mascot3d.mood-big .gl-host { animation: wooble3d .45s ease; }
@keyframes wooble3d {
  0% { transform: scale(1) rotate(0); }
  30% { transform: scale(1.1) rotate(-6deg); }
  60% { transform: scale(.96) rotate(4deg); }
  100% { transform: scale(1) rotate(0); }
}
@media (prefers-reduced-motion: reduce) {
  .mascot3d.mood-sad .gl-host,
  .mascot3d.mood-big .gl-host { animation: none; }
}
</style>
