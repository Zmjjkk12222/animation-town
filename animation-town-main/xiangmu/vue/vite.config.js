import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'

export default defineConfig({
  plugins: [
    vue(),
    // 34MB 的 GLB 模型交给浏览器强缓存：首次加载后，重复进入小镇不再重新下载。
    {
      name: 'glb-long-cache',
      configureServer(server) {
        server.middlewares.use((req, res, next) => {
          if (req.url && req.url.split('?')[0].endsWith('.glb')) {
            res.setHeader('Cache-Control', 'public, max-age=604800, immutable')
          }
          next()
        })
      }
    }
  ],
  // 依赖预构建只扫描应用真正入口(src/main.js)，避免 esbuild 误扫 public/ 下
  // 3D 小镇与奶蛙游戏的原生 importmap 页面，报 "three could not be resolved"。
  // 这些页面的 three 由各自 HTML 内的 importmap 提供，不需要 npm 包，也不该被预构建。
  optimizeDeps: {
    entries: ['src/main.js'],
    exclude: ['three', 'three/addons/GLTFLoader.js', 'three/addons/OrbitControls.js']
  },
  server: {
    // 监听所有网卡(true 等价于 0.0.0.0)，本地 localhost 与局域网其他设备均可访问，
    // 不再依赖写死的 LAN IP（原 192.168.68.59 在 IP 变化/换网络时会起不来）。
    host: true,
    port: 5173,
    // 开发环境把 /api 代理到 Spring Boot 后端（8081）。
    // 后端现已监听 0.0.0.0，用 localhost 最稳妥，不受本机 IP 变化影响。
    proxy: {
      '/api': {
        target: 'http://localhost:8081',
        changeOrigin: true
      },
      // 用户上传的头像等静态资源：/uploads -> 后端静态资源目录
      '/uploads': {
        target: 'http://localhost:8081',
        changeOrigin: true
      },
      // 亲子游戏联机 WebSocket：/ws -> ws://localhost:8081
      '/ws': {
        target: 'ws://localhost:8081',
        ws: true,
        changeOrigin: true
      },
      // LibreCorsa 赛车模拟器：独立 Next.js 服务(3000)，
      // 用同域前缀代理给游戏大厅 iframe，避免跨域/Origin 限制。
      '/librecorsa': {
        target: 'http://localhost:3000',
        changeOrigin: true,
        ws: true
      }
    }
  }
})
