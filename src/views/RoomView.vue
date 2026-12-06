<template>
  <div class="video-section">
    <div>
      <SearchableSelect
        :options="videoList"
        v-model="videoURL"
        placeholder="Начните вводить название видео..."
        not-found-text="Видео не найдено"
        @add-video="showModal = true"
        @update:model-value="onVideoSelected"
        @delete="onDeleteVideo"
        :loading="isLoading"
      />
      <VideoUploader v-model="showModal" />
    </div>

    <RoomPlayer
      v-if="videoFileName"
      :key="videoFileName"
      ref="player"
      :file-name="videoFileName"
      @playback="sendMessage"
    />
    <div class="placeholder" v-else>
      <p>Введите название видео для воспроизведения</p>
    </div>
  </div>

  <div class="log">
    <h4>События:</h4>
    <ul>
      <li v-for="(entry, index) in log" :key="index">
        [{{ new Date(entry.timestamp).toLocaleTimeString() }}] {{ entry.message }}
      </li>
    </ul>
  </div>
</template>

<script setup lang="ts">
import type { Folder, Item } from '@/components/FolderTypes';
import RoomPlayer from '@/components/RoomPlayer.vue';
import SearchableSelect from '@/components/SearchableSelect.vue';
import { ref, computed, onMounted, onUnmounted, watch } from 'vue';
import { useRoute } from 'vue-router';
import VideoUploader from './VideoUploader.vue';

const route = useRoute();
const videoURL = ref<Item | null>(null);
const videoList = ref<Folder[]>([]);
const isLoading = ref(true);
const log = ref<{ message: string; timestamp: number }[]>([]);
const showModal = ref(false);
const player = ref<InstanceType<typeof RoomPlayer> | null>(null);
const videoFileName = computed(() => videoURL.value?.key?.trim() ?? '');

type PlaybackCommand = 'play' | 'pause' | 'seek';
let ws: WebSocket | null = null;
let reconnectTimer: ReturnType<typeof setTimeout> | undefined;
let pendingPlayback: { type: PlaybackCommand; time: number } | undefined;

const addLog = (message: string) => {
  log.value.unshift({ message, timestamp: Date.now() });
  if (log.value.length > 50) log.value.pop();
};

const onVideoSelected = async (item: Item | null) => {
  pendingPlayback = undefined;
  if (!item) return;
  const query = new URLSearchParams({ key: String(route.params.roomCode), file_name: item.key });
  try {
    const response = await fetch('/api/room/setVideo?' + query);
    if (!response.ok) throw new Error('HTTP ' + response.status);
    if (videoFileName.value === item.key) sendMessage('change-video', 0, item.key);
    addLog('Видео для комнаты изменено');
  } catch (error) {
    addLog('Не удалось сохранить выбор видео: ' + error);
  }
};

const onDeleteVideo = async (item: Item | null) => {
  if (!item) return;
  const response = await fetch('/api/video/delete?' + new URLSearchParams({ file_name: item.key }));
  if (response.ok) {
    addLog('Видео удалено');
    videoList.value = videoList.value.filter(folder => folder.Items.key !== item.key);
  }
};

const connect = () => {
  const roomCode = route.params.roomCode as string;
  if (!roomCode) {
    addLog('Код комнаты не указан');
    return;
  }
  const roomHost = import.meta.env.VITE_BASE_URL_ROOM_SERVICE;
  const protocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
  const base = roomHost ? 'ws://' + roomHost + '/room/ws' : protocol + '//' + window.location.host + '/api/room/ws';
  ws = new WebSocket(base + '?' + new URLSearchParams({ key: roomCode }));
  ws.onopen = () => addLog('Подключено к серверу');
  ws.onmessage = (event) => {
    try {
      handleWSMessage(JSON.parse(event.data));
    } catch (error) {
      console.error('Ошибка обработки команды комнаты', error);
    }
  };
  ws.onclose = () => {
    addLog('Соединение закрыто');
    reconnectTimer = setTimeout(connect, 3000);
  };
  ws.onerror = () => addLog('Ошибка WebSocket');
};

const handleWSMessage = (message: { type?: unknown; time?: unknown; payload?: unknown }) => {
  if (message.type === 'change-video' && typeof message.payload === 'string' && message.payload.trim()) {
    pendingPlayback = undefined;
    videoURL.value = { key: message.payload, label: 'Видео комнаты' };
    return;
  }
  const type = message.type;
  if (type !== 'play' && type !== 'pause' && type !== 'seek') return;
  // Протокол комнаты пропускает поле time, когда позиция равна нулю.
  const time = message.time ?? 0;
  if (typeof time !== 'number' || !Number.isFinite(time) || time < 0) return;
  if (player.value) player.value.sync(type, time);
  else pendingPlayback = { type, time };
};

const sendMessage = (type: PlaybackCommand | 'change-video', time: number, payload?: string) => {
  if (ws?.readyState === WebSocket.OPEN) ws.send(JSON.stringify({ type, time, payload }));
};

onMounted(async () => {
  connect();
  try {
    const response = await fetch('/api/room?' + new URLSearchParams({ key: String(route.params.roomCode) }));
    if (response.ok) {
      const room = await response.json();
      if (!videoURL.value && room.video.Valid && room.video.String) {
        videoURL.value = { key: room.video.String, label: 'Видео комнаты' };
      }
    } else {
      addLog('Ошибка получения данных о комнате: ' + response.status);
    }
  } catch (error) {
    addLog('Ошибка получения данных о комнате');
    console.error(error);
  }

  try {
    const response = await fetch('/api/video/all');
    if (response.ok) {
      const data: { FileName: string; VideoName: string }[] | null = await response.json();
      videoList.value = (data ?? []).map(video => ({
        Name: 'Видео',
        Items: { key: video.FileName, label: video.VideoName || 'Без названия' },
      }));
    } else {
      addLog('Ошибка загрузки видео: ' + response.status);
    }
  } catch (error) {
    addLog('Сетевая ошибка при загрузке видео');
    console.error(error);
  } finally {
    isLoading.value = false;
  }
});

watch(player, (current) => {
  if (!current || !pendingPlayback) return;
  current.sync(pendingPlayback.type, pendingPlayback.time);
  pendingPlayback = undefined;
});

onUnmounted(() => {
  clearTimeout(reconnectTimer);
  if (ws) {
    ws.onclose = null;
    ws.close();
  }
});
</script>

<style scoped>
.video-section {
  display: flex;
  width: 100%;
  gap: 20px;
  font-family: Arial, sans-serif;
}

.placeholder {
  margin: 40px 0;
  padding: 40px;
  text-align: center;
  color: #999;
  border: 2px dashed #ddd;
  border-radius: 8px;
  background-color: #f9f9f9;
}

.log {
  max-height: 150px;
  overflow-y: auto;
  border: 1px solid #eee;
  padding: 10px;
  font-size: 12px;
  color: #555;
  background: #f8f8f8;
  border-radius: 4px;
}
</style>
