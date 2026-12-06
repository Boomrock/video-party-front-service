<template>
  <div class="room-player">
    <video
      ref="video"
      controls
      playsinline
      muted
      preload="auto"
      @loadedmetadata="onMetadata"
      @canplay="onCanPlay"
      @emptied="ready = false"
      @waiting="onWaiting"
      @error="onVideoError"
      @timeupdate="rememberPosition"
      @play="onPlay"
      @pause="onPause"
    />
    <div v-if="status" class="player-status" role="status">
      <span>{{ status }}</span>
      <button v-if="failed" type="button" @click="retry">Повторить загрузку</button>
    </div>
    <VideoSubtitles :file-name="fileName" :video="video" :ready="ready" />
  </div>
</template>

<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref } from 'vue'
import VideoSubtitles from './VideoSubtitles.vue'

const props = defineProps<{ fileName: string }>()
const emit = defineEmits<{
  playback: [type: 'play' | 'pause', time: number]
}>()

const video = ref<HTMLVideoElement | null>(null)
const ready = ref(false)
const failed = ref(false)
const status = ref('Загрузка видео…')
const retryDelays = [1200, 2400, 4800]
let attempts = 0
let streamId = 0
let releaseHls: (() => void) | undefined
let retryTimer: ReturnType<typeof setTimeout> | undefined
let active = false
let position = 0
let shouldPlay = true
let ignorePlay = false
let ignorePause = false

const source = () => `/api/video/hls/${encodeURIComponent(props.fileName)}/main.m3u8`

function closeStream() {
  streamId++
  active = false
  ready.value = false
  ignorePlay = false
  ignorePause = false
  releaseHls?.()
  releaseHls = undefined
  const media = video.value
  if (media?.hasAttribute('src')) {
    media.removeAttribute('src')
    media.load()
  }
}

function recover(message: string, retryable: boolean) {
  if (!active) return
  closeStream()
  const delay = retryDelays[attempts]
  if (retryable && delay !== undefined) {
    attempts++
    status.value = `Восстанавливаем воспроизведение (${attempts}/${retryDelays.length})…`
    retryTimer = setTimeout(() => {
      retryTimer = undefined
      void openStream()
    }, delay)
    return
  }
  failed.value = true
  status.value = message
}

async function openStream() {
  const media = video.value
  if (!media) return

  const id = ++streamId
  active = true
  try {
    if (media.canPlayType('application/vnd.apple.mpegurl')) {
      media.src = source()
      return
    }

    const { default: Hls } = await import('hls.js')
    if (id !== streamId) return
    if (!Hls.isSupported()) {
      recover('Этот браузер не поддерживает воспроизведение HLS.', false)
      return
    }

    const hls = new Hls({ lowLatencyMode: false, backBufferLength: 10, startPosition: position })
    releaseHls = () => hls.destroy()
    hls.on(Hls.Events.ERROR, (_event, error) => {
      if (id !== streamId || !error.fatal) return
      const retryable = error.type === Hls.ErrorTypes.NETWORK_ERROR || error.type === Hls.ErrorTypes.MEDIA_ERROR
      recover('Не удалось продолжить воспроизведение. Видео может ещё обрабатываться.', retryable)
    })
    hls.once(Hls.Events.MEDIA_ATTACHED, () => hls.loadSource(source()))
    hls.attachMedia(media)
  } catch {
    if (id === streamId) recover('Не удалось запустить плеер.', false)
  }
}

function retry() {
  attempts = 0
  failed.value = false
  status.value = 'Загрузка видео…'
  void openStream()
}

function rememberPosition() {
  const media = video.value
  if (ready.value && media && Number.isFinite(media.currentTime)) position = media.currentTime
}

function restorePosition() {
  const media = video.value
  if (!ready.value || !media) return
  const end = Number.isFinite(media.duration) ? media.duration : position
  const target = Math.min(position, end)
  if (Math.abs(media.currentTime - target) > 0.1) media.currentTime = target
}

function applyPlayback(playing: boolean) {
  const media = video.value
  if (!ready.value || !media || playing === !media.paused) return
  if (playing) {
    const id = streamId
    ignorePlay = true
    media.play().catch(() => {
      if (id === streamId) ignorePlay = false
    })
  } else {
    ignorePause = true
    media.pause()
  }
}

function sync(type: 'play' | 'pause' | 'seek', time: number) {
  position = time
  restorePosition()
  if (type !== 'seek') {
    shouldPlay = type === 'play'
    applyPlayback(shouldPlay)
  }
}

function onMetadata() {
  if (!active) return
  ready.value = true
  restorePosition()
  applyPlayback(shouldPlay)
}

function onCanPlay() {
  if (active) status.value = ''
}

function onWaiting() {
  if (ready.value && video.value && !video.value.paused) status.value = 'Буферизация видео…'
}

function onVideoError() {
  if (!video.value?.error) return
  recover('Не удалось загрузить видео. Повторите попытку.', video.value.error.code !== MediaError.MEDIA_ERR_ABORTED)
}

function onPlay() {
  const suppressed = ignorePlay
  ignorePlay = false
  if (!ready.value || suppressed) return
  shouldPlay = true
  rememberPosition()
  emit('playback', 'play', position)
}

function onPause() {
  const suppressed = ignorePause
  ignorePause = false
  if (!ready.value || suppressed) return
  shouldPlay = false
  rememberPosition()
  emit('playback', 'pause', position)
}

defineExpose({ sync })
onMounted(() => void openStream())
onBeforeUnmount(() => {
  clearTimeout(retryTimer)
  closeStream()
})
</script>

<style scoped>
.room-player {
  min-width: 0;
  flex: 1;
}

video {
  display: block;
  width: 100%;
  max-height: 75vh;
  background: #000;
  border-radius: 8px;
}

.player-status {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.75rem;
  padding: 0.75rem;
}
</style>
