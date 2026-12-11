<script setup>
import { ref, computed, onMounted, onBeforeUnmount, watch } from 'vue'
import Toast from './Toast.vue'
import GameHall from './GameHall.vue'
import FriendChat from './FriendChat.vue'
import UserProfile from './UserProfile.vue'
import AvatarImg from './AvatarImg.vue'
import { useToast } from '../composables/feedback.js'
import { getRecommend, getFavorites, addFavorite, removeFavorite } from '../api/animation.js'
import { getFriends, searchUsers, applyFriend, getPendingRequests, acceptFriend, declineFriend, removeFriend } from '../api/friend.js'
import { getUnread } from '../api/message.js'
import { unreadBy, setUnread, clearUnread, onMessage } from '../net/realtime.js'
import { consumeOpenGame, gameEntryTick, requestOpenGame } from '../composables/gameEntry.js'
import { startNaiwa } from '../api/naiwa.js'

const props = defineProps({
  user: { type: Object, default: () => ({}) }
})
const emit = defineEmits(['logout', 'go-admin', 'update-user'])
const { toast } = useToast()

// 召唤奶龙桌宠：调后端启动本地 exe，后端会避免重复启动
const petStarting = ref(false)
async function startPet() {
  if (petStarting.value) return
  petStarting.value = true
  try {
    const info = await startNaiwa()
    toast(info?.started ? '🐉 奶龙桌宠已启动！' : '🐉 奶龙桌宠已经在运行啦～')
  } catch (e) {
    toast(e.message || '桌宠启动失败，请稍后再试～', { type: 'err' })
  } finally {
    petStarting.value = false
  }
}

const roleLabel = computed(() => (props.user.role === 'parent' ? '家长' : '小朋友'))

// 用户个人页（点击头像/昵称打开）
const profileOpen = ref(false)

// 头像更新后同步：更新本地登录态（sessionStorage），并通知父组件刷新 currentUser
function onProfileUpdated(updated) {
  if (!updated) return
  try {
    sessionStorage.setItem('town_user', JSON.stringify(updated))
  } catch (e) {}
  emit('update-user', updated)
}

// ============================================================
// 左侧竖版导航（仿腾讯视频首页布局）
// ============================================================
const tab = ref('home')
const sideOpen = ref(false)   // 移动端侧边栏开关
const navMain = [
  { key: 'home', label: '首页', icon: '🏠' },
  { key: 'all', label: '全部动画', icon: '🎬' },
  { key: 'fav', label: '我的收藏', icon: '⭐' },
  { key: 'friend', label: '我的好友', icon: '🤝' },
  { key: 'game', label: '亲子游戏', icon: '🎮' }
]

// ============================================================
// 数据与分类
// ============================================================
const CAT_EMOJI = {
  '冒险': '🌳', '治愈': '⭐', '科普': '🦖', '推理': '🐱', '科幻': '🚀', '音乐': '🐠',
  '科学': '🔧', '创意': '🧱', '美食': '☁️', '语文': '📖', '搞笑': '🤡', '友情': '🤝',
  '童话': '👸', '自然': '🦁', '运动': '🏓', '历史': '🏮', '动物': '🐼', '恐龙': '🦕',
  '艺术': '🎨',
  // v2 新增动画类型
  '神话': '🐉', '机器人': '🤖', '益智': '🧩', '舞蹈': '🩰', '校园': '🎒',
  '睡前故事': '🌙', '环保': '🌱', '昆虫': '🦋', '交通': '🚄', '国风': '🏯'
}
const catEmoji = (c) => CAT_EMOJI[c] || '🎬'

// 每个分类一对渐变色，用于海报底色（鲜艳的儿童风格调色板）
const CAT_GRAD = {
  '冒险': ['#9be7b4', '#43c97e'], '治愈': ['#cdbcff', '#9c7cff'], '科普': ['#a6e9f3', '#38c3da'],
  '推理': ['#ffd9a6', '#ffa24d'], '科幻': ['#b3caff', '#6290ff'], '音乐': ['#a6d8ff', '#4fabff'],
  '科学': ['#ffd9b0', '#ff9f5e'], '创意': ['#ffc6e6', '#ff7ec6'], '美食': ['#ffe6a6', '#ffc84f'],
  '语文': ['#d6baff', '#a97cff'], '搞笑': ['#ffbcbc', '#ff7171'], '友情': ['#aef0d2', '#52d3a4'],
  '童话': ['#ffc6e6', '#ff7ec6'], '自然': ['#c0eca6', '#74cc4c'], '运动': ['#b3d4ff', '#549bff'],
  '历史': ['#ecd0a3', '#cc9552'], '动物': ['#cdeba0', '#8ccc4d'], '恐龙': ['#ffe6a6', '#ffc84f'],
  '艺术': ['#dcbaff', '#b27cff'],
  // v2 新增动画类型
  '神话': ['#ffe0b0', '#ffb25e'], '机器人': ['#c9d6ff', '#7f9bff'], '益智': ['#b8f0e2', '#4fd4b0'],
  '舞蹈': ['#ffd0e8', '#ff85c2'], '校园': ['#c8f0b8', '#7ed460'], '睡前故事': ['#c8d0f8', '#8a9bff'],
  '环保': ['#c0f0c8', '#5cd47e'], '昆虫': ['#e0d0ff', '#a88cff'], '交通': ['#d0e8ff', '#6ab0ff'],
  '国风': ['#f3d9b8', '#d8a05e']
}
const catGrad = (c) => (CAT_GRAD[c] ? CAT_GRAD[c].join(', ') : '#cfe8ff, #a6d8ff')

const kw = ref('')            // 搜索关键词
const cat = ref('全部')       // "热播"区分类筛选
const all = ref([])           // 全部动画
const favorites = ref([])     // 我的收藏
const loading = ref(true)

const favIds = computed(() => new Set(favorites.value.map(a => a.id)))
const byHot = computed(() => [...all.value].sort((a, b) => b.hot - a.hot))

// 分类列表（由数据动态生成）
const categories = computed(() => {
  const map = new Map()
  all.value.forEach(a => { if (a.category) map.set(a.category, (map.get(a.category) || 0) + 1) })
  return ['全部', ...[...map.entries()].sort((x, y) => y[1] - x[1]).map(e => e[0])]
})
const catCount = (c) => all.value.filter(a => a.category === c).length

// 热播网格：分类筛选 + 热度/默认排序
const hotOnly = ref(false)
const gridList = computed(() => {
  let list = cat.value === '全部' ? all.value : all.value.filter(a => a.category === cat.value)
  return hotOnly.value ? [...list].sort((a, b) => b.hot - a.hot) : list
})

// 搜索
const searching = computed(() => kw.value.trim().length > 0)
const results = computed(() => {
  const k = kw.value.trim().toLowerCase()
  if (!k) return []
  return all.value.filter(a =>
    (a.title || '').toLowerCase().includes(k) ||
    (a.category || '').toLowerCase().includes(k) ||
    (a.description || '').toLowerCase().includes(k)
  )
})
function clearKw() { kw.value = '' }

// 从侧边栏分类跳转到"全部动画"并选中分类
function goCat(c) {
  tab.value = 'all'
  cat.value = c
  clearKw()
}

// ============================================================
// 轮播 Banner（热度 Top5 · 6 秒连播，右侧缩略图轨可点击切换）
// 连播节奏由底部进度条的 CSS 动画驱动：动画跑完即切下一条，
// 悬停 / 手动暂停时动画同步暂停，进度与切换时刻永远不错位。
// ============================================================
const BANNER_MS = 6000
const banners = computed(() => byHot.value.slice(0, 5))
const bannerIdx = ref(0)
const banner = computed(() => banners.value[bannerIdx.value] || null)

const hovering = ref(false)          // 鼠标是否停在 Banner 上
const manualPaused = ref(false)      // 用户手动点了"暂停连播"
const bannerPaused = computed(() => hovering.value || manualPaused.value)

function nextBanner() {              // 进度条动画结束后自动切下一条
  if (!banners.value.length) return
  bannerIdx.value = (bannerIdx.value + 1) % banners.value.length
}
function pickBanner(i) { bannerIdx.value = i }   // 手动切换：进度条重挂 key，动画从头开始
function toggleBanner() { manualPaused.value = !manualPaused.value }

// ============================================================
// 3D 动画小镇（首页内嵌查看器）
// ------------------------------------------------------------
// 资源放在 public/3d-town，Vite 会原样输出。两个 glb 加起来约 35MB，
// 所以等区块滚动进入视野时才挂载 iframe，避免拖慢首屏。
// ============================================================
const town3dEl = ref(null)
const town3dActive = ref(false)
let town3dObserver = null

function openTown3dFull() {
  window.open('/3d-town/viewer_combined.html', '_blank', 'noopener')
}

function setupTown3dObserver() {
  if (town3dActive.value) return
  if (!town3dEl.value || typeof IntersectionObserver === 'undefined') {
    town3dActive.value = true
    return
  }
  town3dObserver = new IntersectionObserver((entries) => {
    if (entries.some(e => e.isIntersecting)) {
      town3dActive.value = true
      town3dObserver.disconnect()
      town3dObserver = null
    }
  }, { rootMargin: '150px' })
  town3dObserver.observe(town3dEl.value)
}

onBeforeUnmount(() => {
  if (town3dObserver) {
    town3dObserver.disconnect()
    town3dObserver = null
  }
})

watch(tab, (v) => { if (v === 'home') setupTown3dObserver() }, { flush: 'post' })

// 飙升榜（右上角紧凑榜单）
const rankList = computed(() => byHot.value.slice(0, 5))
const rankMedal = (i) => (['🥇', '🥈', '🥉'][i] || (i + 1))

// ============================================================
// 加载 / 收藏
// ============================================================
async function load() {
  if (!props.user || !props.user.id) return
  loading.value = true
  try {
    const [list, fav] = await Promise.all([
      getRecommend(100),
      getFavorites(props.user.id)
    ])
    all.value = list || []
    favorites.value = fav || []
  } catch (err) {
    toast(err.message || '加载失败，请稍后再试～')
  } finally {
    loading.value = false
  }
}

async function toggleFav(a) {
  if (!props.user || !props.user.id) return
  try {
    if (favIds.value.has(a.id)) {
      await removeFavorite(props.user.id, a.id)
      favorites.value = favorites.value.filter(x => x.id !== a.id)
      toast(`已取消收藏《${a.title}》`)
    } else {
      await addFavorite(props.user.id, a.id)
      favorites.value = [...favorites.value, a]
      toast(`已收藏《${a.title}》❤️`)
    }
  } catch (err) {
    toast(err.message || '操作失败，请稍后再试～')
  }
}

// ============================================================
// 好友功能（列表 + 搜索 + 申请 + 审批 + 删除）
// ============================================================
const friends = ref([])          // 我的好友列表
const friendLoading = ref(false)
const friendKw = ref('')         // 搜索昵称关键词
const friendResults = ref([])    // 搜索结果
const friendSearched = ref(false) // 是否已执行过搜索（控制结果区显示）
const friendSearching = ref(false)
const requests = ref([])         // 我收到的待处理好友申请

const roleText = (r) => (r === 'parent' ? '家长' : '小朋友')

async function loadFriends() {
  if (!props.user || !props.user.id) return
  friendLoading.value = true
  try {
    friends.value = (await getFriends(props.user.id)) || []
    loadUnread()
  } catch (err) {
    toast(err.message || '好友列表加载失败，请稍后再试～')
  } finally {
    friendLoading.value = false
  }
}

// ------------------------------------------------------------
// 好友聊天（抽屉面板，点好友卡片上的 💬 打开）
// ------------------------------------------------------------
const chatFriend = ref(null)   // 当前正在聊天的好友对象
// 未读数直接用全局实时连接维护的状态：服务端推 {t:'chat'} 时自动 +1
const unreadMap = unreadBy

async function loadUnread() {
  if (!props.user || !props.user.id) return
  try {
    setUnread((await getUnread(props.user.id)) || {})
  } catch (err) {
    // 未读数失败不影响主流程
  }
}

function openChat(u) {
  chatFriend.value = u
  clearUnread(u.id)
}

function closeChat() {
  chatFriend.value = null
  loadUnread()
}

async function loadRequests() {
  if (!props.user || !props.user.id) return
  try {
    requests.value = (await getPendingRequests(props.user.id)) || []
  } catch (err) {
    requests.value = []
  }
}

async function doFriendSearch() {
  if (!props.user || !props.user.id) return
  friendSearching.value = true
  friendSearched.value = true
  try {
    friendResults.value = (await searchUsers(props.user.id, friendKw.value.trim())) || []
  } catch (err) {
    toast(err.message || '搜索失败，请稍后再试～')
  } finally {
    friendSearching.value = false
  }
}

async function doApplyFriend(u) {
  if (!props.user || !props.user.id) return
  try {
    await applyFriend(props.user.id, u.id)
    toast(`已向 ${u.nickname} 发出好友申请，等 TA 同意吧～`)
    // 同步搜索结果里的「已申请」标记
    friendResults.value = friendResults.value.map(r => (r.id === u.id ? { ...r, isApplied: true } : r))
  } catch (err) {
    toast(err.message || '申请失败，请稍后再试～')
  }
}

async function doAcceptRequest(r) {
  if (!props.user || !props.user.id) return
  try {
    await acceptFriend(props.user.id, r.id)
    toast(`已和 ${r.nickname} 成为好朋友啦 🤝`)
    requests.value = requests.value.filter(x => x.id !== r.id)
    await loadFriends()
  } catch (err) {
    toast(err.message || '操作失败，请稍后再试～')
  }
}

async function doDeclineRequest(r) {
  if (!props.user || !props.user.id) return
  try {
    await declineFriend(props.user.id, r.id)
    toast(`已拒绝 ${r.nickname} 的好友申请`)
    requests.value = requests.value.filter(x => x.id !== r.id)
  } catch (err) {
    toast(err.message || '操作失败，请稍后再试～')
  }
}

async function doRemoveFriend(u) {
  if (!props.user || !props.user.id) return
  try {
    await removeFriend(props.user.id, u.id)
    toast(`已删除好友 ${u.nickname}`)
    // 双向同步：列表移除 + 搜索结果恢复"可申请"
    friends.value = friends.value.filter(f => f.id !== u.id)
    friendResults.value = friendResults.value.map(r => (r.id === u.id ? { ...r, isFriend: false, isApplied: false } : r))
  } catch (err) {
    toast(err.message || '删除失败，请稍后再试～')
  }
}

// 切到"我的好友"页签时刷新列表与申请（在线状态随游戏 WebSocket 变化）
watch(tab, (v) => { if (v === 'friend') { loadFriends(); loadRequests(); startFriendPoll() } else { stopFriendPoll() } })

// ------------------------------------------------------------
// 好友在线状态实时同步
// ------------------------------------------------------------
// 1) 服务端在好友上线/离线时会通过 WebSocket 推 {t:'presence', userId, online}，
//    收到后立即点亮/置灰列表里对应好友，不再依赖"切一下页签"才刷新；
// 2) 每 30s 静默轮询一次列表兜底（推送丢失 / 广播前已查库的场景也能自愈）。
let unsubPresence = null
let friendPollTimer = null
const FRIEND_POLL_MS = 30000

/** 就地更新某好友的在线状态，并保持"在线优先、昵称次之"的排序与后端一致 */
function applyPresence(userId, online) {
  const id = Number(userId)
  let changed = false
  const next = friends.value.map((f) => {
    if (f.id === id && f.online !== online) {
      changed = true
      return { ...f, online }
    }
    return f
  })
  if (changed) {
    next.sort((a, b) => {
      if (a.online !== b.online) return a.online ? -1 : 1
      return (a.nickname || '').localeCompare(b.nickname || '')
    })
    friends.value = next
  }
}

/** 静默刷新好友列表：不闪 loading，失败也不打扰用户 */
async function silentReloadFriends() {
  if (!props.user || !props.user.id) return
  try {
    friends.value = (await getFriends(props.user.id)) || []
  } catch (e) { /* 兜底轮询失败保持现状 */ }
}

function startFriendPoll() {
  stopFriendPoll()
  friendPollTimer = setInterval(() => {
    if (typeof document !== 'undefined' && document.hidden) return // 后台标签页不轮询
    silentReloadFriends()
  }, FRIEND_POLL_MS)
}

function stopFriendPoll() {
  if (friendPollTimer) {
    clearInterval(friendPollTimer)
    friendPollTimer = null
  }
}

// 接受联机邀请后：切到「亲子游戏乐园」Tab。
// 真正"打开冰娃与火娃弹窗"由 GameHall 消费同一个信号完成（谁先挂载谁处理）。
watch(gameEntryTick, () => {
  if (tab.value === 'game') return
  tab.value = 'game'
  clearKw()
  sideOpen.value = false
})

/** 侧边栏「恐怖游戏」：一键切到游戏乐园并打开奶蛙乐园（第一人称惊悚迷宫） */
function openHorrorGame() {
  requestOpenGame('milk-frog-park')
  if (tab.value !== 'game') { tab.value = 'game'; clearKw() }
  sideOpen.value = false
}

/** 侧边栏「赛车模拟」：一键切到游戏乐园并打开 LibreCorsa（独立 3D 赛车） */
function openRacingGame() {
  requestOpenGame('librecorsa')
  if (tab.value !== 'game') { tab.value = 'game'; clearKw() }
  sideOpen.value = false
}

/** 侧边栏「像素赛车」：一键切到游戏乐园并打开像素赛车（本地静态伪 3D 竞速） */
function openPixelRacer() {
  requestOpenGame('pixel-racer')
  if (tab.value !== 'game') { tab.value = 'game'; clearKw() }
  sideOpen.value = false
}

// ============================================================
// 视频播放器（保留原有逻辑）
// ============================================================
const playerOpen = ref(false)
const playerUrl = ref('')          // 真正塞进 iframe 的地址（可能是转换后的嵌入地址）
const playerExternalUrl = ref('')  // 原始链接，供「在浏览器中打开」使用
const playerTitle = ref('')
const playerHq = ref(false)        // 清晰度：默认流畅，避免高清流造成卡顿

const VIDEO_MAP = {
  '海底总动员': 'https://www.baidu.com/sf/vsearch?pd=video&wd=%E6%B5%B7%E5%BA%95%E6%80%BB%E5%8A%A8%E5%91%98%E5%8A%A8%E7%94%BB%E7%89%87&tn=vsearch&lid=c0ccd349000547b6&ie=utf-8&rsv_pq=c0ccd349000547b6&rsv_spt=5&rsv_bp=1&f=8&atn=index',
  '小小发明家': 'https://www.bilibili.com/video/BV1YsBeBmEDo?t=533.5'
}

/**
 * 把后台配置的地址规范化为「可嵌入 iframe 播放」的地址。
 * B 站普通视频页禁止 iframe 嵌套，必须换成官方嵌入播放器。
 * 流畅优先：autoplay=0 点播才缓冲、high_quality=0 自适应、danmaku=0 关弹幕省性能。
 */
function toEmbedUrl(raw, hq = false) {
  if (!raw) return ''
  const url = String(raw).trim()
  const bv = url.match(/(?:\/video\/|[?&]bvid=)(BV[0-9A-Za-z]+)/i)
  const av = bv ? null : url.match(/(?:\/video\/av|[?&]aid=)(\d+)/i)
  if (bv || av) {
    const idPart = bv ? `bvid=${bv[1]}` : `aid=${av[1]}`
    return `https://player.bilibili.com/player.html?${idPart}&page=1&autoplay=0&high_quality=${hq ? 1 : 0}&danmaku=0&as_wide=1`
  }
  return url
}

function play(a) {
  if (!a) return
  recordWatch(a)
  // 优先级：后台 playUrl > 旧内置映射 > 搜索兜底
  const raw = (a.playUrl || a.play_url || '').trim() ||
    VIDEO_MAP[a.title] ||
    ('https://www.baidu.com/sf/vsearch?pd=video&wd=' + encodeURIComponent(a.title + '动画片'))
  playerTitle.value = a.title
  playerExternalUrl.value = raw
  playerHq.value = false   // 每次打开都从流畅模式开始
  playerUrl.value = toEmbedUrl(raw, false)
  playerOpen.value = true
}

function closePlayer() {
  playerOpen.value = false
  playerUrl.value = ''
  playerExternalUrl.value = ''
  playerHq.value = false
}

/** 切换清晰度会重新加载 iframe，视频从头开始。 */
function setQuality(hq) {
  if (playerHq.value === hq || !playerExternalUrl.value) return
  playerHq.value = hq
  playerUrl.value = toEmbedUrl(playerExternalUrl.value, hq)
}

function openExternal() {
  const url = playerExternalUrl.value || playerUrl.value
  if (url) window.open(url, '_blank', 'noopener')
}

// ============================================================
// 观看历史（本地存储，按用户隔离；播放时记录，最多保留 30 条）
// ============================================================
const HIST_KEY = (uid) => 'atown_hist_' + (uid || 'guest')
const HIST_MAX = 30
const watchHistory = ref([])
const histOpen = ref(false)

function loadHistory() {
  try {
    const raw = localStorage.getItem(HIST_KEY(props.user && props.user.id))
    watchHistory.value = raw ? JSON.parse(raw) : []
  } catch (e) { watchHistory.value = [] }
}

function recordWatch(a) {
  if (!a || !a.id) return
  const item = {
    id: a.id, title: a.title, cover: a.cover,
    category: a.category, hot: a.hot, description: a.description, ts: Date.now()
  }
  const list = watchHistory.value.filter(x => x.id !== a.id)
  list.unshift(item)
  watchHistory.value = list.slice(0, HIST_MAX)
  try {
    localStorage.setItem(HIST_KEY(props.user && props.user.id), JSON.stringify(watchHistory.value))
  } catch (e) {}
}

function clearHistory() {
  watchHistory.value = []
  try { localStorage.removeItem(HIST_KEY(props.user && props.user.id)) } catch (e) {}
}

function replayFromHistory(h) {
  histOpen.value = false
  play(h)
}

function relativeTime(ts) {
  const diff = Date.now() - ts
  const m = 60000, h = 3600000, d = 86400000
  if (diff < m) return '刚刚'
  if (diff < h) return Math.floor(diff / m) + ' 分钟前'
  if (diff < d) return Math.floor(diff / h) + ' 小时前'
  if (diff < 7 * d) return Math.floor(diff / d) + ' 天前'
  try { return new Date(ts).toLocaleDateString('zh-CN') } catch (e) { return '' }
}

onMounted(() => {
  load(); loadHistory(); loadFriends(); loadRequests()
  setupTown3dObserver()
  // 好友上下线实时推送：无论当前在哪个页签都订阅，
  // 保证切回"好友"页签时状态就是准的
  unsubPresence = onMessage((msg) => {
    if (msg.t !== 'presence') return
    applyPresence(msg.userId, !!msg.online)
  })
})

onBeforeUnmount(() => {
  if (unsubPresence) { unsubPresence(); unsubPresence = null }
  stopFriendPoll()
})
</script>

<template>
  <div class="site">
    <!-- ============ 左侧竖版导航栏 ============ -->
    <aside class="side" :class="{ open: sideOpen }">
      <div class="side-logo">
        <span class="logo-badge">🌟</span>
        <span class="logo-name">动画小镇</span>
      </div>

      <nav class="side-nav">
        <button
          v-for="t in navMain" :key="t.key"
          class="snav" :class="{ active: tab === t.key && !searching }"
          type="button" @click="tab = t.key; clearKw(); sideOpen = false"
        >
          <span class="snav-ico">{{ t.icon }}</span>
          <span class="snav-txt">{{ t.label }}</span>
        </button>

        <!-- 恐怖游戏入口：一键启动奶蛙乐园 -->
        <button class="snav horror-entry" type="button" @click="openHorrorGame">
          <span class="snav-ico">👻</span>
          <span class="snav-txt">恐怖游戏</span>
          <span class="horror-hot">NEW</span>
        </button>

        <!-- 赛车模拟入口：一键启动 LibreCorsa -->
        <button class="snav racing-entry" type="button" @click="openRacingGame">
          <span class="snav-ico">🏁</span>
          <span class="snav-txt">赛车模拟</span>
          <span class="racing-hot">3D</span>
        </button>

        <!-- 像素赛车入口：一键启动本地像素赛车 -->
        <button class="snav pixel-entry" type="button" @click="openPixelRacer">
          <span class="snav-ico">🕹️</span>
          <span class="snav-txt">像素赛车</span>
          <span class="pixel-hot">NEW</span>
        </button>

        <!-- 后台管理系统入口 -->
        <button class="snav admin-entry" type="button" @click="emit('go-admin'); sideOpen = false">
          <span class="snav-ico">🛡️</span>
          <span class="snav-txt">后台管理系统</span>
        </button>

        <div class="side-sep">动漫频道</div>
        <button
          v-for="c in categories.filter(c => c !== '全部')" :key="'sc' + c"
          class="snav" :class="{ active: tab === 'all' && cat === c && !searching }"
          type="button" @click="goCat(c); sideOpen = false"
        >
          <span class="snav-ico">{{ catEmoji(c) }}</span>
          <span class="snav-txt">{{ c }}</span>
          <span class="snav-cnt">{{ catCount(c) }}</span>
        </button>
      </nav>

      <div class="side-user" @click="profileOpen = true">
        <span class="u-ava"><AvatarImg :avatar-url="user.avatarUrl" :avatar="user.avatar" fallback="🦄" /></span>
        <span class="u-meta">
          <b class="u-name">{{ user.nickname || '小探险家' }}</b>
          <i class="u-role">{{ roleLabel }}</i>
        </span>
        <span class="u-caret">›</span>
      </div>
    </aside>
    <!-- 移动端遮罩 -->
    <div v-if="sideOpen" class="side-mask" @click="sideOpen = false"></div>

    <!-- ============ 右侧主区域 ============ -->
    <div class="main">
      <!-- 顶栏：汉堡(窄屏) + 搜索 + 用户 -->
      <header class="topbar">
        <button class="burger" type="button" @click="sideOpen = !sideOpen" aria-label="菜单">☰</button>

        <div class="search">
          <span class="s-ico">🔍</span>
          <input
            v-model="kw"
            type="text"
            placeholder="搜索动画、分类，例如：恐龙 / 治愈 / 冒险"
            @keyup.enter="tab = 'home'"
          />
          <button v-if="searching" class="s-clear" type="button" @click="clearKw" aria-label="清空">✕</button>
        </div>

        <div class="top-me">
          <button
            class="pet-btn" type="button" :disabled="petStarting"
            title="召唤奶龙桌宠到桌面" @click="startPet"
          >
            <span class="pet-btn-ico">🐉</span>
            <span>{{ petStarting ? '召唤中…' : '召唤桌宠' }}</span>
          </button>
          <div class="hist-wrap">
            <button
              class="hist-btn" type="button" :class="{ on: histOpen }"
              :title="`观看历史（${watchHistory.length}）`"
              @click="histOpen = !histOpen"
            >
              <span class="hist-ico">🕘</span>
              <i v-if="watchHistory.length" class="hist-dot">{{ watchHistory.length > 99 ? '99+' : watchHistory.length }}</i>
            </button>
          </div>
          <span class="top-me-user" @click="profileOpen = true">
            <span class="top-ava"><AvatarImg :avatar-url="user.avatarUrl" :avatar="user.avatar" fallback="🦄" /></span>
            <span class="top-name">{{ user.nickname || '小探险家' }}</span>
          </span>
        </div>
      </header>

      <!-- ============ 首页视图 ============ -->
      <template v-if="tab === 'home'">
        <!-- 搜索结果优先展示 -->
        <section v-if="searching" class="sec">
          <h2 class="sec-h">🔎 找到 {{ results.length }} 部相关动画</h2>
          <p v-if="!results.length" class="empty">没有找到相关动画，换个关键词试试～</p>
          <div v-else class="grid">
            <div v-for="a in results" :key="'r' + a.id" class="pcard" :style="{ '--g': catGrad(a.category) }" @click="play(a)">
              <button class="heart" :class="{ on: favIds.has(a.id) }" type="button" @click.stop="toggleFav(a)">
                {{ favIds.has(a.id) ? '❤️' : '🤍' }}
              </button>
              <div class="ppos"><span class="pemoji">{{ a.cover }}</span><span class="pplay">▶</span></div>
              <div class="pinfo">
                <div class="ptitle" :title="a.title">{{ a.title }}</div>
                <div class="pmeta">{{ a.category }} · 🔥{{ a.hot }}</div>
              </div>
            </div>
          </div>
        </section>

        <template v-else>
          <!-- ============ 大幅连播 Banner（仿腾讯视频首页头图） ============ -->
          <section
            v-if="banner" class="banner"
            @mouseenter="hovering = true" @mouseleave="hovering = false"
          >
            <!-- 背景层：每个 banner 一层，切换时交叉淡入，形成连播过渡 -->
            <div class="bn-stage" aria-hidden="true">
              <div
                v-for="(b, i) in banners" :key="'bg' + b.id"
                class="bn-bg" :class="{ on: i === bannerIdx }"
                :style="{ '--g': catGrad(b.category) }"
              >
                <span class="bn-emoji">{{ b.cover }}</span>
              </div>
            </div>

            <Transition name="bn-swap" mode="out-in">
              <div class="bn-info" :key="'info' + banner.id">
                <span class="bn-badge">✨ 热度 No.{{ bannerIdx + 1 }} · {{ banner.category }}</span>
                <h1 class="bn-title">{{ banner.title }}</h1>
                <p class="bn-desc">{{ banner.description }}</p>
                <div class="bn-meta">
                  <span>{{ catEmoji(banner.category) }} {{ banner.category }}</span>
                  <i>·</i><span>🔥 热度 {{ banner.hot }}</span>
                  <i>·</i><span>{{ favIds.has(banner.id) ? '已收藏' : '未收藏' }}</span>
                </div>
                <div class="bn-btns">
                  <button class="bn-play" type="button" @click="play(banner)">▶ 立即播放</button>
                  <button
                    class="bn-fav" :class="{ on: favIds.has(banner.id) }" type="button"
                    @click="toggleFav(banner)"
                  >{{ favIds.has(banner.id) ? '❤️ 已收藏' : '🤍 收藏' }}</button>
                </div>
              </div>
            </Transition>

            <!-- 右侧缩略图轨 + 连播开关 -->
            <div class="bn-rail">
              <button
                class="rail-toggle" :class="{ paused: bannerPaused }" type="button"
                :title="bannerPaused ? '继续连播' : '暂停连播'"
                @click="toggleBanner"
              >{{ manualPaused ? '▶ 继续连播' : 'Ⅱ 连播中' }}</button>
              <button
                v-for="(b, i) in banners" :key="'bn' + b.id"
                class="rail-item" :class="{ active: i === bannerIdx }"
                :style="{ '--g': catGrad(b.category) }"
                type="button" @click="pickBanner(i)" :title="b.title"
              >
                <span class="rail-emoji">{{ b.cover }}</span>
                <span class="rail-name">{{ b.title }}</span>
              </button>
            </div>

            <!-- 连播进度条：动画跑满 6s 自动切下一条；暂停时同步冻结 -->
            <div class="bn-progress" aria-hidden="true">
              <i
                :key="'bar' + bannerIdx" :class="{ paused: bannerPaused }"
                :style="{ animationDuration: BANNER_MS + 'ms' }"
                @animationend="nextBanner"
              ></i>
            </div>
          </section>

          <!-- ============ 3D 动画小镇（首页内嵌） ============ -->
          <section ref="town3dEl" class="sec town3d-sec">
            <div class="sec-row">
              <h2 class="sec-h">🏰 3D 动画小镇</h2>
              <button class="town3d-full" type="button" @click="openTown3dFull">⛶ 全屏查看</button>
            </div>
            <div class="town3d-box">
              <img
                v-if="!town3dActive"
                class="town3d-poster"
                src="/3d-town/preview.png"
                alt="3D 动画小镇预览"
                @click="town3dActive = true"
              />
              <iframe
                v-else
                class="town3d-iframe"
                src="/3d-town/viewer_combined.html"
                title="3D 动画小镇"
                allow="fullscreen"
                referrerpolicy="no-referrer"
              ></iframe>
            </div>
            <p class="town3d-tip">
              🖱️ 拖动旋转 · 滚轮缩放 · WASD 操控小人漫步 · 点「全屏查看」玩得更尽兴
            </p>
          </section>

          <!-- ============ 飙升榜（横向紧凑） ============ -->
          <section class="sec">
            <h2 class="sec-h">🔥 飙升榜</h2>
            <div class="ranks">
              <div v-for="(a, i) in rankList" :key="'rk' + a.id" class="rank-chip" @click="play(a)">
                <span class="rk-no" :class="'c' + (i < 3 ? i + 1 : 0)">{{ rankMedal(i) }}</span>
                <span class="rk-emoji" :style="{ '--g': catGrad(a.category) }">{{ a.cover }}</span>
                <div class="rk-main">
                  <div class="rk-title">{{ a.title }}</div>
                  <div class="rk-meta">{{ a.category }} · 🔥{{ a.hot }}</div>
                </div>
                <button class="rk-fav" :class="{ on: favIds.has(a.id) }" type="button" @click.stop="toggleFav(a)">
                  {{ favIds.has(a.id) ? '❤️' : '🤍' }}
                </button>
              </div>
            </div>
          </section>

          <!-- ============ 重烧热播：分类 tabs + 海报网格 ============ -->
          <section class="sec">
            <div class="sec-row">
              <h2 class="sec-h">📺 重烧热播</h2>
              <button class="hot-toggle" :class="{ on: hotOnly }" type="button" @click="hotOnly = !hotOnly">
                {{ hotOnly ? '🔥 热度优先' : '↕ 默认排序' }}
              </button>
            </div>

            <div class="tabs">
              <button
                v-for="c in categories" :key="c"
                :class="{ active: cat === c }" @click="cat = c"
              >{{ c === '全部' ? '全部' : c }}<i v-if="c !== '全部'" class="tab-cnt">{{ catCount(c) }}</i></button>
            </div>

            <p v-if="loading" class="empty">正在加载动画…🌈</p>
            <p v-else-if="!gridList.length" class="empty">这个分类暂时没有动画～</p>
            <div v-else class="grid">
              <div v-for="a in gridList" :key="'g' + a.id" class="pcard" :style="{ '--g': catGrad(a.category) }" @click="play(a)">
                <button class="heart" :class="{ on: favIds.has(a.id) }" type="button" @click.stop="toggleFav(a)">
                  {{ favIds.has(a.id) ? '❤️' : '🤍' }}
                </button>
                <span class="phot">🔥{{ a.hot }}</span>
                <div class="ppos"><span class="pemoji">{{ a.cover }}</span><span class="pplay">▶</span></div>
                <div class="pinfo">
                  <div class="ptitle" :title="a.title">{{ a.title }}</div>
                  <div class="pmeta">{{ a.category }} · {{ a.description }}</div>
                </div>
              </div>
            </div>
          </section>

          <!-- ============ 亲子游戏入口卡片 ============ -->
          <section class="sec">
            <div class="play-card">
              <div class="pc-figures">
                <span class="pc-ice">❄</span>
                <span class="pc-fire">🔥</span>
              </div>
              <div class="pc-text">
                <h2 class="pc-title">🎮 亲子游戏乐园 · {{ 29 }} 款小游戏</h2>
                <p class="pc-desc">
                  贪吃蛇、俄罗斯方块、打地鼠、换装小屋……点开即玩，全部离线可玩；
                  还有同屏双人的「冰娃与火娃」，和爸爸妈妈一起闯关！
                </p>
                <div class="pc-tags">
                  <span>🎪 29 款游戏</span><span>👨‍👩‍👧 双人同屏</span><span>⌨️ 键盘 / 触屏</span><span>📴 不用联网</span>
                </div>
              </div>
              <button class="pc-btn" type="button" @click="tab = 'game'">开始游戏 ▶</button>
            </div>
          </section>
        </template>
      </template>

      <!-- ============ 全部动画视图 ============ -->
      <section v-else-if="tab === 'all' && !searching" class="sec">
        <h2 class="sec-h">🎬 全部动画（{{ gridList.length }} 部）</h2>
        <div class="tabs">
          <button
            v-for="c in categories" :key="c"
            :class="{ active: cat === c }" @click="cat = c"
          >{{ c === '全部' ? '全部' : catEmoji(c) + ' ' + c }}<i v-if="c !== '全部'" class="tab-cnt">{{ catCount(c) }}</i></button>
        </div>
        <p v-if="loading" class="empty">正在加载动画…🌈</p>
        <p v-else-if="!gridList.length" class="empty">这个分类暂时没有动画～</p>
        <div v-else class="grid">
          <div v-for="a in gridList" :key="'a' + a.id" class="pcard" :style="{ '--g': catGrad(a.category) }" @click="play(a)">
            <button class="heart" :class="{ on: favIds.has(a.id) }" type="button" @click.stop="toggleFav(a)">
              {{ favIds.has(a.id) ? '❤️' : '🤍' }}
            </button>
            <span class="phot">🔥{{ a.hot }}</span>
            <div class="ppos"><span class="pemoji">{{ a.cover }}</span><span class="pplay">▶</span></div>
            <div class="pinfo">
              <div class="ptitle" :title="a.title">{{ a.title }}</div>
              <div class="pmeta">{{ a.category }} · {{ a.description }}</div>
            </div>
          </div>
        </div>
      </section>

      <!-- ============ 我的收藏视图 ============ -->
      <section v-else-if="tab === 'fav' && !searching" class="sec">
        <h2 class="sec-h">⭐ 我的收藏（{{ favorites.length }}）</h2>
        <p v-if="!favorites.length" class="empty">还没有收藏，去首页点 🤍 收藏喜欢的动画吧～</p>
        <div v-else class="grid">
          <div v-for="a in favorites" :key="'f' + a.id" class="pcard" :style="{ '--g': catGrad(a.category) }" @click="play(a)">
            <button class="heart on" type="button" @click.stop="toggleFav(a)">❤️</button>
            <span class="phot">🔥{{ a.hot }}</span>
            <div class="ppos"><span class="pemoji">{{ a.cover }}</span><span class="pplay">▶</span></div>
            <div class="pinfo">
              <div class="ptitle" :title="a.title">{{ a.title }}</div>
              <div class="pmeta">{{ a.category }} · {{ a.description }}</div>
            </div>
          </div>
        </div>
      </section>

      <!-- ============ 我的好友视图 ============ -->
      <section v-else-if="tab === 'friend' && !searching" class="sec">
        <h2 class="sec-h">🤝 我的好友（{{ friends.length }}）</h2>

        <!-- 待处理的好友申请 -->
        <template v-if="requests.length">
          <h3 class="f-sub">📩 好友申请（{{ requests.length }}）</h3>
          <div class="f-list req-list">
            <div v-for="r in requests" :key="'req' + r.id" class="f-card">
              <span class="f-ava">{{ r.avatar || '🧒' }}</span>
              <div class="f-main">
                <div class="f-name" :title="r.nickname">{{ r.nickname }}</div>
                <div class="f-meta">{{ roleText(r.role) }}<span v-if="r.remark"> · 「{{ r.remark }}」</span></div>
              </div>
              <button class="f-btn ok" type="button" @click="doAcceptRequest(r)">✓ 同意</button>
              <button class="f-btn no" type="button" @click="doDeclineRequest(r)">✕ 拒绝</button>
            </div>
          </div>
        </template>

        <!-- 搜索加好友 -->
        <div class="f-search">
          <input
            v-model="friendKw"
            type="text"
            placeholder="输入小伙伴的昵称搜索，例如：朵朵"
            @keyup.enter="doFriendSearch"
          />
          <button class="f-search-btn" type="button" :disabled="friendSearching" @click="doFriendSearch">
            {{ friendSearching ? '搜索中…' : '🔍 搜小伙伴' }}
          </button>
        </div>

        <!-- 搜索结果 -->
        <template v-if="friendSearched">
          <h3 class="f-sub">🔎 搜索结果（{{ friendResults.length }}）</h3>
          <p v-if="!friendSearching && !friendResults.length" class="empty">
            没有找到这个昵称的小伙伴，换个关键词试试～
          </p>
          <div v-else class="f-list">
            <div v-for="u in friendResults" :key="'fs' + u.id" class="f-card">
              <span class="f-ava">{{ u.avatar || '🧒' }}</span>
              <div class="f-main">
                <div class="f-name" :title="u.nickname">{{ u.nickname }}</div>
                <div class="f-meta">
                  {{ roleText(u.role) }}
                  <i v-if="u.online" class="f-online">· 在线</i>
                </div>
              </div>
              <button v-if="u.isFriend" class="f-btn done" type="button" disabled>已是好友</button>
              <button v-else-if="u.isApplied" class="f-btn done" type="button" disabled>已申请</button>
              <button v-else class="f-btn" type="button" @click="doApplyFriend(u)">＋ 加好友</button>
            </div>
          </div>
        </template>

        <!-- 好友列表 -->
        <h3 class="f-sub">👧👦 我的小伙伴</h3>
        <p v-if="friendLoading" class="empty">正在加载好友…🌈</p>
        <p v-else-if="!friends.length" class="empty">
          还没有好友，用上面的搜索框找到小伙伴，加一个吧～
        </p>
        <div v-else class="f-list">
          <div v-for="u in friends" :key="'fr' + u.id" class="f-card">
            <span class="f-ava" :class="{ online: u.online }">{{ u.avatar || '🧒' }}</span>
            <div class="f-main">
              <div class="f-name" :title="u.nickname">{{ u.nickname }}</div>
              <div class="f-meta">
                {{ roleText(u.role) }}
                <i v-if="u.online" class="f-online">· 在线</i>
              </div>
            </div>
            <div class="f-ops">
              <button
                class="f-chat" type="button"
                :title="'和 ' + u.nickname + ' 聊天'"
                @click="openChat(u)"
              >
                💬
                <i v-if="unreadMap[u.id]" class="f-badge">{{ unreadMap[u.id] > 99 ? '99+' : unreadMap[u.id] }}</i>
              </button>
              <button
                class="f-del" type="button"
                :title="'删除好友 ' + u.nickname"
                @click="doRemoveFriend(u)"
              >✕</button>
            </div>
          </div>
        </div>
      </section>

      <!-- ============ 亲子游戏视图 ============ -->
      <section v-else-if="tab === 'game' && !searching" class="sec">
        <GameHall :user="user" />
      </section>

      <footer class="foot">动画小镇 · 给小朋友的动画频道 🌟</footer>
    </div>
  </div>

  <!-- ============ 观看历史下拉面板（右上角） ============ -->
  <div v-if="histOpen" class="hist-backdrop" @click="histOpen = false"></div>
  <div v-if="histOpen" class="hist-panel">
    <div class="hist-head">
      <span class="hist-h-title">🕘 观看历史</span>
      <button v-if="watchHistory.length" class="hist-clear" type="button" @click="clearHistory">清空</button>
    </div>
    <div class="hist-list">
      <p v-if="!watchHistory.length" class="hist-empty">还没有观看记录，去首页播放喜欢的动画吧～</p>
      <button
        v-for="h in watchHistory" :key="'h' + h.id"
        class="hist-item" type="button" @click="replayFromHistory(h)"
      >
        <span class="hist-emoji" :style="{ '--g': catGrad(h.category) }">{{ h.cover }}</span>
        <span class="hist-main">
          <span class="hist-title" :title="h.title">{{ h.title }}</span>
          <span class="hist-meta">{{ h.category }} · {{ relativeTime(h.ts) }}</span>
        </span>
        <span class="hist-play">▶</span>
      </button>
    </div>
  </div>

  <!-- ============ 视频播放弹窗（保留） ============ -->
  <div v-if="playerOpen" class="player-mask" @click.self="closePlayer">
    <div class="player">
      <div class="player-head">
        <span class="player-title">▶ {{ playerTitle }}</span>
        <button class="player-close" type="button" @click="closePlayer" aria-label="关闭">✕</button>
      </div>
      <div class="player-frame">
        <iframe v-if="playerUrl" :src="playerUrl" title="动画视频" referrerpolicy="no-referrer" allow="autoplay; encrypted-media; picture-in-picture" allowfullscreen></iframe>
        <div v-else class="player-loading">稍等，正在打开视频…</div>
      </div>
      <div class="player-foot">
        <span class="player-tip">默认流畅模式，卡顿会自动降清晰度；切换清晰度会重新加载视频</span>
        <div class="player-actions">
          <div class="quality-switch" role="group" aria-label="清晰度">
            <button type="button" :class="{ active: !playerHq }" @click="setQuality(false)">流畅</button>
            <button type="button" :class="{ active: playerHq }" @click="setQuality(true)">高清</button>
          </div>
          <button class="player-open" type="button" @click="openExternal">🔗 在浏览器中打开</button>
        </div>
      </div>
    </div>
  </div>

  <!-- 好友聊天抽屉（点好友卡片上的 💬 打开，Esc 或点遮罩关闭） -->
  <FriendChat
    v-if="chatFriend"
    :user="props.user"
    :friend="chatFriend"
    @close="closeChat"
  />

  <!-- 用户个人页（点头像/昵称打开：上传头像、改密码、退出登录） -->
  <UserProfile
    v-if="profileOpen"
    :user="props.user"
    @close="profileOpen = false"
    @logout="emit('logout')"
    @updated="onProfileUpdated"
  />

  <Toast />
</template>

<style scoped>
/* ============================================================
   明亮儿童风格主题（柔和天空蓝→奶油粉→暖黄，圆润卡片 + 珊瑚粉点缀）
   ============================================================ */
.site {
  --ink: #3a3a5e;          /* 主文字（深蓝紫） */
  --ink-soft: #7a7a9c;     /* 次要文字 */
  --ink-faint: #a6a6c4;    /* 更弱文字 */
  --card: #ffffff;         /* 卡片底色 */
  --line: rgba(120, 140, 190, .16);   /* 描边 */
  --accent: #ff6fa5;       /* 珊瑚粉 */
  --accent2: #6db8ff;      /* 天空蓝 */

  display: flex;
  min-height: 100vh;
  color: var(--ink);
  text-align: left;
  background:
    radial-gradient(circle at 12% 12%, rgba(255, 209, 102, .30), transparent 38%),
    radial-gradient(circle at 88% 8%, rgba(129, 212, 250, .35), transparent 42%),
    radial-gradient(circle at 82% 88%, rgba(186, 255, 201, .30), transparent 45%),
    radial-gradient(circle at 20% 90%, rgba(255, 198, 230, .30), transparent 45%),
    linear-gradient(160deg, #eaf6ff 0%, #fef3ff 46%, #fff7e6 100%);
  background-attachment: fixed;
}

/* ============ 左侧竖版导航栏 ============ */
.side {
  position: fixed; top: 0; bottom: 0; left: 0; z-index: 20;
  width: 200px; flex-shrink: 0;
  display: flex; flex-direction: column;
  background: rgba(255, 255, 255, .85);
  backdrop-filter: blur(10px);
  border-right: 1px solid var(--line);
  box-shadow: 2px 0 24px rgba(120, 140, 190, .12);
  padding: 18px 10px 14px;
  overflow-y: auto;
  scrollbar-width: thin;
  scrollbar-color: #d6def0 transparent;
}
.side::-webkit-scrollbar { width: 4px; }
.side::-webkit-scrollbar-thumb { background: #d6def0; border-radius: 4px; }

.side-logo { display: flex; align-items: center; gap: 8px; padding: 2px 8px 16px; }
.logo-badge {
  width: 34px; height: 34px; flex-shrink: 0;
  display: flex; align-items: center; justify-content: center; font-size: 18px;
  border-radius: 50%;
  background: radial-gradient(circle at 35% 35%, #fff6c8, #ffd23f);
  box-shadow: 0 0 16px rgba(255, 210, 63, .5);
}
.logo-name { font-size: 17px; font-weight: bold; color: var(--ink); letter-spacing: 1px; }

.side-nav { flex: 1; display: flex; flex-direction: column; gap: 2px; }
.side-sep {
  margin: 14px 8px 6px; font-size: 11px; color: var(--ink-faint); letter-spacing: 2px;
}
.snav {
  display: flex; align-items: center; gap: 10px;
  width: 100%; border: none; cursor: pointer; font-family: var(--font);
  background: transparent; color: var(--ink-soft);
  padding: 9px 12px; border-radius: 12px; font-size: 14px;
  transition: .18s; text-align: left;
}
.snav:hover { background: rgba(109, 184, 255, .14); color: var(--ink); }
.snav.active {
  background: linear-gradient(90deg, rgba(255, 111, 165, .20), rgba(109, 184, 255, .12));
  color: var(--accent); font-weight: bold;
}
.snav-ico { font-size: 16px; width: 22px; text-align: center; flex-shrink: 0; }
.snav-txt { flex: 1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.snav-cnt { font-size: 11px; color: var(--ink-faint); flex-shrink: 0; }

/* 后台管理系统入口：与普通导航稍作区分（蓝紫点缀） */
.admin-entry {
  margin-top: 8px;
  border: 1px dashed rgba(109, 184, 255, .55);
  color: #5b7fd6;
}
.admin-entry:hover { background: rgba(109, 184, 255, .16); color: #3f66c0; }
/* 恐怖游戏入口：暗紫色，和普通导航/后台入口区分 */
.horror-entry {
  background: linear-gradient(135deg, rgba(60, 40, 95, .10), rgba(120, 70, 190, .06));
  border: 1px solid rgba(150, 105, 210, .28);
}
.horror-entry:hover { background: rgba(150, 105, 210, .20); color: #6b3fb0; }
.horror-hot {
  font-size: 9px; font-weight: 800; letter-spacing: .3px;
  color: #fff; background: linear-gradient(135deg, #a06bff, #7240c0);
  border-radius: 999px; padding: 1px 6px; flex-shrink: 0;
}
.racing-entry {
  background: linear-gradient(135deg, rgba(230, 90, 50, .10), rgba(245, 160, 40, .06));
  border: 1px solid rgba(230, 120, 60, .30);
}
.racing-entry:hover { background: rgba(235, 120, 60, .20); color: #c2511f; }
.racing-hot {
  font-size: 9px; font-weight: 800; letter-spacing: .3px;
  color: #fff; background: linear-gradient(135deg, #ff8a4c, #e04b2c);
  border-radius: 999px; padding: 1px 6px; flex-shrink: 0;
}

/* 像素赛车入口：复古街机蓝绿，和 3D 赛车模拟区分 */
.pixel-entry {
  background: linear-gradient(135deg, rgba(40, 170, 160, .10), rgba(90, 140, 230, .06));
  border: 1px solid rgba(50, 160, 180, .30);
}
.pixel-entry:hover { background: rgba(50, 170, 180, .20); color: #1f7a86; }
.pixel-hot {
  font-size: 9px; font-weight: 800; letter-spacing: .3px;
  color: #fff; background: linear-gradient(135deg, #4fd8c0, #2f9fd0);
  border-radius: 999px; padding: 1px 6px; flex-shrink: 0;
}

.side-user {
  display: flex; align-items: center; gap: 8px;
  border-top: 1px solid var(--line);
  padding: 12px 6px 2px; margin-top: 10px;
  cursor: pointer;
}
.u-ava {
  font-size: 18px; width: 34px; height: 34px; flex-shrink: 0;
  display: flex; align-items: center; justify-content: center;
  background: #f0f3ff; border-radius: 50%; overflow: hidden;
}
.u-meta { flex: 1; display: flex; flex-direction: column; line-height: 1.2; min-width: 0; }
.u-name { font-size: 13px; color: var(--ink); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.u-role { font-size: 11px; font-style: normal; color: var(--accent); }
.u-caret { color: var(--ink-faint); font-size: 18px; flex-shrink: 0; }

.side-mask { display: none; }

/* ============ 主区域 ============ */
.main { flex: 1; min-width: 0; margin-left: 200px; padding: 0 26px 30px; }

/* 顶栏 */
.topbar {
  position: sticky; top: 0; z-index: 15;
  display: flex; align-items: center; gap: 16px;
  padding: 14px 2px;
  background: linear-gradient(180deg, rgba(255, 255, 255, .92), rgba(255, 255, 255, .7) 70%, transparent);
  backdrop-filter: blur(8px);
}
.burger { display: none; }

.search {
  flex: 1; max-width: 560px;
  display: flex; align-items: center; gap: 10px;
  background: #ffffff; border: 1px solid var(--line);
  border-radius: 999px; padding: 9px 18px;
  box-shadow: 0 4px 14px rgba(120, 140, 190, .10);
  transition: .2s;
}
.search:focus-within { border-color: rgba(255, 111, 165, .55); box-shadow: 0 0 0 3px rgba(255, 111, 165, .14); }
.s-ico { font-size: 15px; opacity: .85; }
.search input {
  flex: 1; min-width: 0; border: none; outline: none; background: transparent;
  font-family: var(--font); font-size: 14px; color: var(--ink);
}
.search input::placeholder { color: var(--ink-faint); }
.s-clear {
  border: none; cursor: pointer; background: #eef2ff; color: var(--ink-soft);
  width: 24px; height: 24px; border-radius: 50%; font-size: 12px; line-height: 1; flex-shrink: 0;
}
.s-clear:hover { background: #e0e7ff; color: var(--ink); }

.top-me { display: flex; align-items: center; gap: 8px; margin-left: auto; }
/* 召唤奶龙桌宠按钮 */
.pet-btn {
  display: inline-flex; align-items: center; gap: 5px;
  height: 36px; padding: 0 13px;
  border: 1px solid rgba(120, 200, 170, .55); border-radius: 999px;
  background: linear-gradient(135deg, #eafff6, #f0f7ff);
  color: #2f8f78; font-family: var(--font); font-size: 13px; font-weight: 700;
  cursor: pointer; white-space: nowrap; flex-shrink: 0;
  box-shadow: 0 4px 14px rgba(90, 190, 150, .14);
  transition: transform .18s, box-shadow .18s, background .18s;
}
.pet-btn:hover:not(:disabled) {
  transform: translateY(-2px);
  background: linear-gradient(135deg, #d8fbeb, #e4f1ff);
  box-shadow: 0 7px 18px rgba(90, 190, 150, .26);
}
.pet-btn:active:not(:disabled) { transform: translateY(0); }
.pet-btn:disabled { opacity: .6; cursor: wait; }
.pet-btn-ico { font-size: 16px; line-height: 1; }
.top-me-user {
  display: flex; align-items: center; gap: 8px; cursor: pointer;
}
.top-ava {
  font-size: 20px; width: 30px; height: 30px; flex-shrink: 0;
  display: flex; align-items: center; justify-content: center;
  border-radius: 50%; overflow: hidden; background: #f0f3ff;
}
.top-name { font-size: 13px; color: var(--ink-soft); }

/* 观看历史按钮（顶栏右上） */
.hist-wrap { position: relative; display: flex; align-items: center; }
.hist-btn {
  position: relative; cursor: pointer; font-family: var(--font);
  width: 40px; height: 40px; border-radius: 50%; font-size: 18px; line-height: 1;
  display: flex; align-items: center; justify-content: center;
  border: 1px solid var(--line); background: #fff; color: var(--ink-soft);
  box-shadow: 0 4px 14px rgba(120, 140, 190, .12); transition: .18s; flex-shrink: 0;
}
.hist-btn:hover { color: var(--accent); border-color: rgba(255, 111, 165, .5); transform: translateY(-1px); }
.hist-btn.on { color: #fff; border-color: transparent; background: linear-gradient(120deg, #ff6fa5, #ff8fc4); }
.hist-ico { line-height: 1; }
.hist-dot {
  position: absolute; top: -4px; right: -4px;
  min-width: 18px; height: 18px; padding: 0 4px;
  display: flex; align-items: center; justify-content: center;
  font-size: 11px; font-style: normal; font-weight: bold; color: #fff; line-height: 1;
  background: linear-gradient(120deg, #ff8fc4, #ff6fa5);
  border: 2px solid #fff; border-radius: 999px;
  box-shadow: 0 2px 6px rgba(255, 111, 165, .5);
}

/* 观看历史下拉面板 */
.hist-backdrop { position: fixed; inset: 0; z-index: 55; }
.hist-panel {
  position: fixed; top: 62px; right: 20px; z-index: 60;
  width: 320px; max-width: calc(100vw - 32px); max-height: 70vh;
  display: flex; flex-direction: column;
  background: #fff; border: 1px solid var(--line); border-radius: 18px; overflow: hidden;
  box-shadow: 0 22px 54px rgba(120, 140, 190, .28);
  animation: histIn .18s ease both;
}
@keyframes histIn { from { opacity: 0; transform: translateY(-8px) scale(.98); } to { opacity: 1; transform: translateY(0) scale(1); } }
.hist-head {
  display: flex; align-items: center; justify-content: space-between; gap: 10px;
  padding: 14px 16px; border-bottom: 1px solid var(--line);
  background: linear-gradient(120deg, rgba(255, 143, 196, .14), rgba(109, 184, 255, .12));
}
.hist-h-title { font-size: 15px; font-weight: bold; color: var(--ink); }
.hist-clear {
  border: 1px solid rgba(120, 140, 190, .35); cursor: pointer; font-family: var(--font);
  background: #fff; color: var(--ink-soft); font-size: 12px;
  padding: 5px 12px; border-radius: 999px; transition: .16s;
}
.hist-clear:hover { color: #e35b86; border-color: rgba(255, 111, 165, .6); background: #fff5f9; }
.hist-list { overflow-y: auto; padding: 8px; scrollbar-width: thin; scrollbar-color: #d6def0 transparent; }
.hist-list::-webkit-scrollbar { width: 6px; }
.hist-list::-webkit-scrollbar-thumb { background: #d6def0; border-radius: 6px; }
.hist-empty { font-size: 13px; color: var(--ink-soft); text-align: center; padding: 26px 14px; }
.hist-item {
  display: flex; align-items: center; gap: 10px; width: 100%;
  border: none; cursor: pointer; font-family: var(--font); text-align: left;
  background: transparent; padding: 8px 10px; border-radius: 14px; transition: .15s;
}
.hist-item:hover { background: rgba(109, 184, 255, .12); }
.hist-emoji {
  width: 44px; height: 44px; flex-shrink: 0; border-radius: 12px;
  display: flex; align-items: center; justify-content: center; font-size: 24px;
  background: linear-gradient(135deg, var(--g, #cfe8ff, #a6d8ff));
}
.hist-main { flex: 1; min-width: 0; display: flex; flex-direction: column; line-height: 1.3; }
.hist-title {
  font-size: 13px; font-weight: bold; color: var(--ink);
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}
.hist-meta { font-size: 11px; color: var(--ink-soft); margin-top: 2px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.hist-play {
  flex-shrink: 0; width: 28px; height: 28px; border-radius: 50%;
  display: flex; align-items: center; justify-content: center;
  font-size: 12px; color: #fff; background: linear-gradient(120deg, #ff6fa5, #ff8fc4);
  box-shadow: 0 4px 12px rgba(255, 111, 165, .4); opacity: 0; transition: .15s;
}
.hist-item:hover .hist-play { opacity: 1; }

/* ============ 轮播 Banner ============ */
.banner {
  position: relative; display: flex; gap: 20px;
  border-radius: 24px; overflow: hidden;
  min-height: 400px;
  border: 1px solid var(--line);
  box-shadow: 0 16px 40px rgba(120, 140, 190, .18);
  animation: fadeUp .5s ease both;
  isolation: isolate;
}
/* 背景舞台：多个 banner 各占一层，靠 opacity 交叉淡入实现连播过渡 */
.bn-stage { position: absolute; inset: 0; z-index: -1; overflow: hidden; }
.bn-bg {
  position: absolute; inset: 0;
  background: linear-gradient(115deg, #fff6fb 0%, #eaf6ff 100%);
  opacity: 0;
  transform: scale(1.04);
  transition: opacity .9s ease, transform 1.2s ease;
}
.bn-bg.on { opacity: 1; transform: scale(1); }
.bn-bg::before {
  content: ""; position: absolute; right: -70px; top: -70px;
  width: 360px; height: 360px; border-radius: 50%;
  background: radial-gradient(circle, var(--g, #ffd6e8, #ffb3d9), transparent 70%);
  opacity: .55;
}
.bn-bg::after {
  content: ""; position: absolute; inset: 0;
  background:
    linear-gradient(90deg, rgba(255, 255, 255, .72) 0%, rgba(255, 255, 255, .28) 42%, rgba(255, 255, 255, 0) 72%),
    linear-gradient(0deg, rgba(255, 255, 255, .55), rgba(255, 255, 255, 0) 55%);
}
.bn-emoji {
  position: absolute; right: 12%; top: 50%;
  transform: translateY(-50%) rotate(-6deg);
  font-size: 300px; opacity: .35;
  filter: drop-shadow(0 18px 40px rgba(120, 140, 190, .35));
  animation: bnFloat 7s ease-in-out infinite;
}
@keyframes bnFloat { 0%, 100% { transform: translateY(-52%) rotate(-6deg); } 50% { transform: translateY(-48%) rotate(-3deg); } }

.bn-info {
  align-self: flex-end;
  padding: 34px 30px 34px 34px;
  max-width: 560px;
}
/* 连播切换时文案滑入：出场微退 + 淡出，进场从左滑入 */
.bn-swap-enter-active { transition: opacity .5s ease, transform .55s cubic-bezier(.22, .8, .3, 1); }
.bn-swap-leave-active { transition: opacity .2s ease, transform .2s ease; }
.bn-swap-enter-from { opacity: 0; transform: translateX(-24px); }
.bn-swap-leave-to { opacity: 0; transform: translateX(16px); }
.bn-badge {
  display: inline-block; font-size: 12px; font-weight: bold; color: #fff;
  background: linear-gradient(120deg, #ff8fc4, #ff6fa5);
  padding: 4px 12px; border-radius: 999px;
  box-shadow: 0 4px 14px rgba(255, 111, 165, .4);
}
.bn-title {
  margin: 14px 0 8px; font-size: 42px; line-height: 1.15; color: var(--ink);
  text-shadow: 0 2px 10px rgba(255, 255, 255, .6);
}
.bn-desc {
  margin: 0 0 12px; font-size: 14px; color: #5e5e80; line-height: 1.7;
  display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden;
}
.bn-meta { display: flex; align-items: center; gap: 8px; font-size: 13px; color: var(--ink-soft); margin-bottom: 20px; }
.bn-meta i { font-style: normal; opacity: .5; }
.bn-btns { display: flex; align-items: center; gap: 12px; flex-wrap: wrap; }
.bn-play {
  border: none; cursor: pointer; font-family: var(--font);
  padding: 12px 30px; border-radius: 999px; font-size: 16px; font-weight: bold; color: #fff;
  background: linear-gradient(120deg, #ff6fa5, #ff8fc4);
  box-shadow: 0 8px 22px rgba(255, 111, 165, .4);
  transition: transform .15s, box-shadow .2s;
}
.bn-play:hover { transform: translateY(-2px); box-shadow: 0 12px 28px rgba(255, 111, 165, .5); }
.bn-play:active { transform: scale(.96); }
.bn-fav {
  border: 1px solid rgba(120, 140, 190, .3); cursor: pointer; font-family: var(--font);
  padding: 12px 22px; border-radius: 999px; font-size: 14px; color: var(--ink);
  background: rgba(255, 255, 255, .7); backdrop-filter: blur(4px);
  transition: .18s;
}
.bn-fav:hover { background: rgba(255, 255, 255, .95); }
.bn-fav.on { border-color: transparent; color: #fff; background: linear-gradient(120deg, #ff8fc4, #ff6fa5); }

/* 右侧缩略图轨 */
.bn-rail {
  margin-left: auto; align-self: flex-end;
  display: flex; flex-direction: column; gap: 8px;
  padding: 20px 20px 20px 0;
}
.rail-item {
  position: relative; width: 132px; height: 74px;
  border: 2px solid transparent; border-radius: 14px; overflow: hidden;
  cursor: pointer; font-family: var(--font);
  background: linear-gradient(135deg, var(--g, #cfe8ff, #a6d8ff));
  display: flex; align-items: center; justify-content: center;
  transition: .18s; opacity: .8;
  box-shadow: 0 4px 12px rgba(120, 140, 190, .18);
}
.rail-item:hover { opacity: 1; transform: translateY(-2px); }
.rail-item.active { border-color: #ff6fa5; opacity: 1; box-shadow: 0 6px 18px rgba(255, 111, 165, .4); }
.rail-emoji { font-size: 30px; filter: drop-shadow(0 4px 8px rgba(0, 0, 0, .25)); }
.rail-name {
  position: absolute; left: 0; right: 0; bottom: 0;
  font-size: 11px; color: #fff; text-align: center; padding: 3px 4px;
  background: linear-gradient(transparent, rgba(40, 40, 70, .65));
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}

/* 连播开关（缩略图轨顶部） */
.rail-toggle {
  width: 132px; padding: 5px 0; margin-bottom: 2px;
  border: 1px dashed rgba(120, 140, 190, .45); border-radius: 999px;
  background: rgba(255, 255, 255, .72); backdrop-filter: blur(4px);
  font-family: var(--font); font-size: 11px; color: var(--ink-soft);
  cursor: pointer; transition: .18s;
}
.rail-toggle:hover { background: #fff; color: var(--ink); border-color: rgba(255, 111, 165, .55); }
.rail-toggle.paused { color: #ff6fa5; border-color: rgba(255, 111, 165, .7); border-style: solid; }

/* 连播进度条：跑满一条即切下一个 */
.bn-progress {
  position: absolute; left: 0; right: 0; bottom: 0; height: 4px;
  background: rgba(255, 255, 255, .45);
  z-index: 4; pointer-events: none;
}
.bn-progress i {
  display: block; height: 100%; width: 0;
  border-radius: 0 4px 4px 0;
  background: linear-gradient(90deg, #ffb3d9, #ff6fa5);
  box-shadow: 0 0 10px rgba(255, 111, 165, .7);
  animation-name: bnBar; animation-timing-function: linear; animation-fill-mode: forwards;
}
.bn-progress i.paused { animation-play-state: paused; }
@keyframes bnBar { from { width: 0; } to { width: 100%; } }

/* ============ 内容区块 ============ */
.sec { margin-top: 30px; }

/* 亲子游戏入口卡片 */
.play-card {
  position: relative; display: flex; align-items: center; gap: 22px; flex-wrap: wrap;
  padding: 22px 26px; border-radius: 22px; overflow: hidden;
  background: linear-gradient(115deg, #eaf4ff 0%, #fdf0fb 55%, #fff3e9 100%);
  border: 1px solid var(--line);
  box-shadow: 0 14px 34px rgba(120, 140, 190, .16);
}
.pc-figures { display: flex; align-items: center; gap: 6px; font-size: 44px; line-height: 1; }
.pc-ice { filter: drop-shadow(0 8px 14px rgba(79, 180, 240, .45)); animation: pcBob 3.2s ease-in-out infinite; }
.pc-fire { filter: drop-shadow(0 8px 14px rgba(255, 122, 69, .45)); animation: pcBob 3.2s ease-in-out .5s infinite; }
@keyframes pcBob { 0%, 100% { transform: translateY(0) } 50% { transform: translateY(-7px) } }

.pc-text { flex: 1; min-width: 220px; }
.pc-title { margin: 0 0 6px; font-size: 19px; color: var(--ink); }
.pc-desc { margin: 0 0 10px; font-size: 13px; line-height: 1.7; color: #6b6490; }
.pc-desc b { color: #ff5fa8; }
.pc-tags { display: flex; gap: 8px; flex-wrap: wrap; }
.pc-tags span {
  font-size: 11.5px; color: #6b6490; background: rgba(255, 255, 255, .8);
  border: 1px solid rgba(190, 200, 235, .55); border-radius: 999px; padding: 3px 10px;
}
.pc-btn {
  border: none; cursor: pointer; font-family: var(--font); font-size: 14px; font-weight: bold;
  color: #fff; padding: 11px 24px; border-radius: 999px; flex-shrink: 0;
  background: linear-gradient(120deg, #6fb8ff, #ff8fc4);
  box-shadow: 0 10px 24px rgba(140, 140, 220, .38);
  transition: transform .16s, box-shadow .2s;
}
.pc-btn:hover { transform: translateY(-2px); box-shadow: 0 14px 30px rgba(140, 140, 220, .48); }
.pc-btn:active { transform: scale(.97); }

/* ============ 3D 动画小镇 ============ */
.town3d-sec .sec-h { margin-bottom: 12px; }
.town3d-full {
  border: 1px solid rgba(109, 184, 255, .55); cursor: pointer; font-family: var(--font);
  background: #fff; color: #5b8fd6; font-size: 12px;
  padding: 7px 14px; border-radius: 999px; margin-bottom: 12px;
  box-shadow: 0 3px 10px rgba(120, 140, 190, .10); transition: .18s;
}
.town3d-full:hover { color: #fff; border-color: transparent; background: linear-gradient(120deg, #6db8ff, #57a4f5); }
.town3d-box {
  position: relative; width: 100%; height: 460px;
  border-radius: 20px; overflow: hidden;
  border: 1px solid var(--line);
  background: linear-gradient(160deg, #eaf2ff 0%, #f7f0ff 55%, #ffeaf2 100%);
  box-shadow: 0 14px 34px rgba(120, 140, 190, .18);
  animation: fadeUp .45s ease both;
}
.town3d-poster { width: 100%; height: 100%; display: block; object-fit: cover; cursor: pointer; }
.town3d-iframe { width: 100%; height: 100%; display: block; border: 0; }
.town3d-tip { margin: 10px 2px 0; font-size: 12px; color: var(--ink-soft); }

.sec-row { display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap; }
.sec-h {
  margin: 0 0 14px; font-size: 20px; color: var(--ink); letter-spacing: 1px;
  padding-left: 12px; position: relative;
}
.sec-h::before {
  content: ""; position: absolute; left: 0; top: 50%; transform: translateY(-50%);
  width: 4px; height: 18px; border-radius: 4px;
  background: linear-gradient(180deg, #ffb86b, #ff6fa5);
}
.hot-toggle {
  border: 1px solid var(--line); cursor: pointer; font-family: var(--font);
  background: #ffffff; color: var(--ink-soft); font-size: 12px;
  padding: 7px 14px; border-radius: 999px; transition: .18s; margin-bottom: 14px;
  box-shadow: 0 3px 10px rgba(120, 140, 190, .10);
}
.hot-toggle.on {
  color: #fff; border-color: transparent;
  background: linear-gradient(120deg, #ff6fa5, #ff8fc4);
  box-shadow: 0 4px 14px rgba(255, 111, 165, .35);
}

/* 分类 tabs */
.tabs { display: flex; gap: 8px; flex-wrap: wrap; margin-bottom: 18px; }
.tabs button {
  border: 1px solid var(--line); background: #ffffff; color: var(--ink-soft);
  font-family: var(--font); cursor: pointer; font-size: 13px;
  padding: 7px 16px; border-radius: 999px; transition: .18s;
  display: inline-flex; align-items: center; gap: 6px;
  box-shadow: 0 3px 10px rgba(120, 140, 190, .08);
}
.tabs button:hover { color: var(--ink); border-color: rgba(255, 111, 165, .5); }
.tabs button.active {
  color: #fff; border-color: transparent; font-weight: bold;
  background: linear-gradient(120deg, #ff6fa5, #ff8fc4);
  box-shadow: 0 6px 16px rgba(255, 111, 165, .35);
}
.tab-cnt { font-style: normal; font-size: 11px; opacity: .7; }

/* ============ 海报卡片网格 ============ */
.grid {
  display: grid; gap: 16px;
  grid-template-columns: repeat(auto-fill, minmax(196px, 1fr));
}
.pcard {
  position: relative; border-radius: 16px; overflow: hidden; cursor: pointer;
  background: var(--card); border: 1px solid var(--line);
  box-shadow: 0 8px 20px rgba(120, 140, 190, .14);
  transition: transform .18s, box-shadow .2s, border-color .2s;
  animation: fadeUp .45s ease both;
}
.pcard:hover { transform: translateY(-4px); border-color: rgba(255, 111, 165, .5); box-shadow: 0 16px 34px rgba(120, 140, 190, .24); }
.ppos {
  position: relative; aspect-ratio: 16 / 9;
  background: linear-gradient(135deg, var(--g, #cfe8ff, #a6d8ff));
  display: flex; align-items: center; justify-content: center;
}
.pemoji { font-size: 52px; filter: drop-shadow(0 8px 16px rgba(0, 0, 0, .25)); transition: transform .25s; }
.pcard:hover .pemoji { transform: scale(1.12); }
.pplay {
  position: absolute; inset: 0; display: flex; align-items: center; justify-content: center;
  font-size: 20px; color: #fff;
  background: rgba(40, 40, 70, .42);
  opacity: 0; transition: .2s; pointer-events: none;
}
.pplay::before {
  content: ""; position: absolute; width: 46px; height: 46px; border-radius: 50%;
  background: linear-gradient(120deg, #ff6fa5, #ff8fc4);
  box-shadow: 0 8px 20px rgba(255, 111, 165, .5);
}
.pcard:hover .pplay { opacity: 1; }
.phot {
  position: absolute; top: 8px; left: 8px; z-index: 2;
  font-size: 11px; font-weight: bold; color: #fff;
  background: rgba(40, 40, 70, .55); backdrop-filter: blur(2px);
  padding: 3px 8px; border-radius: 999px;
}
.pinfo { padding: 10px 12px 12px; }
.ptitle { font-size: 14px; font-weight: bold; color: var(--ink); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.pmeta {
  margin-top: 4px; font-size: 12px; color: var(--ink-soft);
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}
.heart {
  position: absolute; top: 8px; right: 8px; z-index: 2;
  border: none; background: rgba(255, 255, 255, .9);
  cursor: pointer; font-size: 15px; line-height: 1;
  width: 28px; height: 28px; border-radius: 50%;
  display: flex; align-items: center; justify-content: center;
  box-shadow: 0 2px 8px rgba(120, 140, 190, .25);
  transition: transform .15s;
}
.heart:hover { transform: scale(1.18); }
.heart.on { animation: beat .4s ease; }
@keyframes beat { 0% { transform: scale(1); } 50% { transform: scale(1.4); } 100% { transform: scale(1); } }

/* ============ 飙升榜 ============ */
.ranks { display: flex; gap: 12px; flex-wrap: wrap; }
.rank-chip {
  flex: 1; min-width: 210px;
  display: flex; align-items: center; gap: 10px;
  background: var(--card); border: 1px solid var(--line);
  border-radius: 16px; padding: 10px 12px; cursor: pointer;
  box-shadow: 0 8px 20px rgba(120, 140, 190, .14);
  transition: .18s; animation: fadeUp .45s ease both;
}
.rank-chip:hover { border-color: rgba(255, 111, 165, .5); transform: translateY(-2px); box-shadow: 0 12px 26px rgba(120, 140, 190, .22); }
.rk-no { font-size: 14px; flex-shrink: 0; width: 22px; text-align: center; }
.rk-emoji {
  width: 44px; height: 44px; flex-shrink: 0; border-radius: 12px;
  display: flex; align-items: center; justify-content: center; font-size: 24px;
  background: linear-gradient(135deg, var(--g, #cfe8ff, #a6d8ff));
}
.rk-main { flex: 1; min-width: 0; }
.rk-title { font-size: 13px; font-weight: bold; color: var(--ink); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.rk-meta { font-size: 11px; color: var(--ink-soft); margin-top: 2px; }
.rk-fav {
  border: none; background: transparent; cursor: pointer; font-size: 16px; flex-shrink: 0;
  padding: 2px; transition: transform .15s;
}
.rk-fav:hover { transform: scale(1.2); }
.rk-fav.on { animation: beat .4s ease; }
.rk-no.c1 { color: #ff7a59; }
.rk-no.c2 { color: #ffb347; }
.rk-no.c3 { color: #7ec8ff; }
.rk-no.c0 { color: var(--ink-faint); }

/* ============ 通用 ============ */
.empty {
  font-size: 13px; color: var(--ink-soft);
  background: #ffffff; border: 1px dashed var(--line);
  border-radius: 16px; padding: 18px; text-align: center;
}
.foot { margin-top: 40px; text-align: center; font-size: 12px; color: var(--ink-faint); }

@keyframes fadeUp { 0% { transform: translateY(12px); opacity: 0; } 100% { transform: translateY(0); opacity: 1; } }

/* ============ 窄屏适配 ============ */
@media (max-width: 900px) {
  .bn-emoji { font-size: 200px; right: 4%; }
  .bn-rail { flex-direction: row; width: 100%; padding: 0 20px 20px; align-items: center; }
  .rail-item { width: 96px; height: 56px; }
  .rail-toggle { width: auto; padding: 5px 12px; margin-bottom: 0; flex-shrink: 0; }
  .banner { flex-wrap: wrap; min-height: 340px; }
  .bn-info { max-width: none; padding: 26px 24px 12px; }
  .bn-title { font-size: 30px; }
}
@media (max-width: 700px) {
  .side {
    transform: translateX(-100%); transition: transform .25s ease;
    width: 230px; box-shadow: 20px 0 50px rgba(80, 100, 160, .25);
  }
  .side.open { transform: translateX(0); }
  .side-mask {
    display: block; position: fixed; inset: 0; z-index: 19;
    background: rgba(60, 80, 140, .35);
  }
  .main { margin-left: 0; padding: 0 14px 24px; }
  .burger {
    display: flex; align-items: center; justify-content: center;
    border: 1px solid var(--line); background: #fff; color: var(--ink);
    width: 38px; height: 38px; border-radius: 12px; font-size: 18px; cursor: pointer; flex-shrink: 0;
  }
  .top-name { display: none; }
  .town3d-box { height: 320px; }
  .town3d-tip { font-size: 11px; }
  .grid { grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 10px; }
}

/* ============ 视频播放弹窗 ============ */
.player-mask {
  position: fixed; inset: 0; z-index: 60;
  background: rgba(80, 90, 140, .35); backdrop-filter: blur(4px);
  display: flex; align-items: center; justify-content: center; padding: 18px;
  animation: pFade .2s ease both;
}
@keyframes pFade { from { opacity: 0; } to { opacity: 1; } }
.player {
  width: min(96vw, 960px); max-height: 92vh; display: flex; flex-direction: column;
  background: #ffffff; border: 1px solid var(--line); border-radius: 18px; overflow: hidden;
  box-shadow: 0 30px 70px rgba(80, 100, 160, .3);
  animation: fadeUp .3s ease both;
}
.player-head {
  display: flex; align-items: center; justify-content: space-between; gap: 12px;
  padding: 14px 18px; color: #fff;
  background: linear-gradient(120deg, #ff8fc4, #ff6fa5);
}
.player-title { font-size: 17px; font-weight: bold; }
.player-close {
  border: none; cursor: pointer; flex-shrink: 0;
  width: 34px; height: 34px; border-radius: 50%; font-size: 16px; line-height: 1;
  background: rgba(255, 255, 255, .25); color: #fff; transition: .15s;
}
.player-close:hover { background: rgba(255, 255, 255, .45); transform: rotate(90deg); }
.player-frame { position: relative; width: 100%; aspect-ratio: 16 / 9; background: #0a0a12; }
.player-frame iframe { width: 100%; height: 100%; border: none; display: block; }
.player-loading { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; color: #fff; font-size: 15px; }
.player-foot {
  display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap;
  padding: 12px 18px; background: #ffffff;
}
.player-tip { font-size: 12px; color: var(--ink-soft); }
.player-actions { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
.quality-switch {
  display: inline-flex; flex-shrink: 0; padding: 3px; border-radius: 10px;
  background: #f0f2f7; border: 1px solid #e3e7f0;
}
.quality-switch button {
  border: none; cursor: pointer; font-family: var(--font);
  padding: 6px 14px; border-radius: 8px; font-size: 13px;
  color: var(--ink-soft); background: transparent; transition: .15s;
}
.quality-switch button:hover { color: #ff6fa5; }
.quality-switch button.active {
  color: #fff; font-weight: bold;
  background: linear-gradient(120deg, #ff6fa5, #ff8fc4);
  box-shadow: 0 3px 10px rgba(255, 111, 165, .35);
}
.player-open {
  border: none; cursor: pointer; font-family: var(--font); flex-shrink: 0;
  padding: 10px 18px; border-radius: 12px; font-size: 14px; color: #fff;
  background: linear-gradient(120deg, #ff6fa5, #ff8fc4);
  box-shadow: 0 6px 14px rgba(255, 111, 165, .4); transition: transform .12s;
}
.player-open:hover { transform: translateY(-2px); }

/* ============ 我的好友（搜索 + 卡片列表） ============ */
.f-search {
  display: flex; gap: 10px; margin: 4px 0 6px; max-width: 480px;
}
.f-search input {
  flex: 1; min-width: 0;
  border: 1px solid var(--line); border-radius: 12px;
  background: #ffffff; padding: 10px 14px;
  font-size: 14px; font-family: var(--font); color: var(--ink);
  outline: none; transition: border-color .15s, box-shadow .15s;
}
.f-search input::placeholder { color: var(--ink-faint); }
.f-search input:focus {
  border-color: var(--accent2);
  box-shadow: 0 0 0 3px rgba(109, 184, 255, .18);
}
.f-search-btn {
  border: none; cursor: pointer; flex-shrink: 0; font-family: var(--font);
  padding: 10px 16px; border-radius: 12px; font-size: 13px; color: #fff;
  background: linear-gradient(120deg, #6db8ff, #57a4f5);
  box-shadow: 0 4px 10px rgba(109, 184, 255, .35); transition: transform .12s, filter .15s;
}
.f-search-btn:hover:not(:disabled) { transform: translateY(-1px); filter: brightness(1.05); }
.f-search-btn:disabled { opacity: .6; cursor: default; }

.f-sub {
  font-size: 14px; color: var(--ink-soft);
  margin: 20px 0 10px; font-weight: normal;
}
.f-list {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(240px, 1fr));
  gap: 12px;
}
.f-card {
  display: flex; align-items: center; gap: 12px;
  background: var(--card); border: 1px solid var(--line);
  border-radius: 14px; padding: 12px 14px;
  transition: transform .18s, box-shadow .18s;
}
.f-card:hover {
  transform: translateY(-2px);
  box-shadow: 0 8px 20px rgba(120, 140, 190, .16);
}
.f-ava {
  font-size: 22px; width: 44px; height: 44px; flex-shrink: 0;
  display: flex; align-items: center; justify-content: center;
  background: #f0f3ff; border-radius: 50%;
}
.f-ava.online {
  background: #e3f9ed;
  box-shadow: 0 0 0 2px #7fe0a8, 0 0 10px rgba(47, 191, 113, .35);
}
.f-main { flex: 1; min-width: 0; }
.f-name {
  font-size: 14px; font-weight: bold; color: var(--ink);
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}
.f-meta { font-size: 12px; color: var(--ink-faint); margin-top: 2px; }
.f-online { font-style: normal; color: #2fbf71; margin-left: 2px; }
.f-btn {
  border: none; cursor: pointer; flex-shrink: 0; font-family: var(--font);
  padding: 8px 14px; border-radius: 10px; font-size: 13px; color: #fff;
  background: linear-gradient(120deg, var(--accent), #ff8fc4);
  box-shadow: 0 4px 10px rgba(255, 111, 165, .35); transition: transform .12s, filter .15s;
}
.f-btn:hover:not(:disabled) { transform: translateY(-1px); filter: brightness(1.05); }
.f-btn.done {
  background: #eef1fa; color: var(--ink-faint);
  box-shadow: none; cursor: default;
}
.f-btn.ok {
  background: linear-gradient(120deg, #35c07c, #54d89a);
  box-shadow: 0 4px 10px rgba(53, 192, 124, .35);
}
.f-btn.no {
  background: #f0eef6; color: #7a7192;
  box-shadow: none;
}
.f-btn.no:hover:not(:disabled) { background: #e6e2f0; color: #5a526e; }
.f-del {
  border: none; cursor: pointer; flex-shrink: 0;
  width: 30px; height: 30px; border-radius: 50%; font-size: 13px; line-height: 1;
  background: #fff2f5; color: #e07a9a; transition: background .15s, color .15s;
}
.f-del:hover { background: #ffe0e9; color: #d9557f; }
.f-ops { display: flex; align-items: center; gap: 6px; flex-shrink: 0; }
.f-chat {
  position: relative;
  border: none; cursor: pointer;
  width: 30px; height: 30px; border-radius: 50%; font-size: 14px; line-height: 1;
  background: #eef6ff; transition: background .15s, transform .12s;
  display: grid; place-items: center;
}
.f-chat:hover { background: #dceaff; transform: translateY(-1px); }
.f-badge {
  position: absolute; top: -3px; right: -3px;
  min-width: 15px; height: 15px; padding: 0 3px;
  border-radius: 8px; background: #ff4d6d; color: #fff;
  font-style: normal; font-size: 9px; line-height: 15px; text-align: center;
  box-shadow: 0 1px 4px rgba(255, 77, 109, .45);
}
</style>
