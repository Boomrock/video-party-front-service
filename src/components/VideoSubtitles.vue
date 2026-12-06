<template>
  <fieldset class="subtitles">
    <legend>Субтитры</legend>

    <div v-if="languages.length" class="subtitle-languages">
      <label>
        Первый язык
        <select v-model="firstLanguage">
          <option value="">Выключены</option>
          <option
            v-for="language in languages"
            :key="language"
            :value="language"
            :disabled="language === secondLanguage"
          >
            {{ languageLabel(language) }}
          </option>
        </select>
      </label>
      <label>
        Второй язык
        <select v-model="secondLanguage">
          <option value="">Выключены</option>
          <option
            v-for="language in languages"
            :key="language"
            :value="language"
            :disabled="language === firstLanguage"
          >
            {{ languageLabel(language) }}
          </option>
        </select>
      </label>
    </div>

    <details>
      <summary>Добавить субтитры</summary>
      <form class="subtitle-upload" @submit.prevent="uploadSubtitle">
        <label>
          Код языка
          <input
            v-model.trim="uploadLanguage"
            required
            maxlength="63"
            pattern="[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8})*"
            placeholder="ru или en"
          />
        </label>
        <label>
          Файл WebVTT
          <input name="subtitle" type="file" accept=".vtt,text/vtt" required />
        </label>
        <button type="submit" :disabled="loading || uploading">
          <template v-if="uploading">Загрузка…</template>
          <template v-else>{{ replacing ? 'Заменить дорожку' : 'Загрузить' }}</template>
        </button>
      </form>
    </details>

    <p v-if="status" role="status">{{ status }}</p>
  </fieldset>

  <Teleport v-if="video && ready" :to="video">
    <track
      v-for="language in selectedLanguages"
      :key="trackURL(language)"
      :ref="showTrack"
      kind="subtitles"
      :srclang="language"
      :label="languageLabel(language)"
      :src="trackURL(language)"
      @error="status = `Не удалось открыть субтитры (${languageLabel(language)}).`"
    />
  </Teleport>
</template>

<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'

const props = defineProps<{
  fileName: string
  video: HTMLVideoElement | null
  ready: boolean
}>()

const languages = ref<string[]>([])
const firstLanguage = ref('')
const secondLanguage = ref('')
const selectedLanguages = computed(() => [firstLanguage.value, secondLanguage.value].filter(Boolean))
const uploadLanguage = ref('')
const replacing = computed(() => languages.value.includes(uploadLanguage.value.toLowerCase()))
const revisions = ref<Record<string, number>>({})
const loading = ref(true)
const uploading = ref(false)
const status = ref('')
const requestController = new AbortController()
const languageNames = new Intl.DisplayNames(['ru'], { type: 'language' })

const subtitleURL = (language?: string) => {
  const path = language ? `/${encodeURIComponent(language)}` : ''
  return `/api/video/subtitles${path}?file_name=${encodeURIComponent(props.fileName)}`
}

const trackURL = (language: string) => `${subtitleURL(language)}&v=${revisions.value[language] ?? 0}`

const languageLabel = (language: string) => {
  try {
    return languageNames.of(language) ?? language
  } catch {
    return language
  }
}

const showTrack = (element: unknown) => {
  if (element instanceof HTMLTrackElement) {
    element.track.mode = 'showing'
  }
}

onMounted(async () => {
  try {
    const response = await fetch(subtitleURL(), { signal: requestController.signal })
    if (!response.ok) throw new Error()
    languages.value = await response.json()
  } catch {
    if (!requestController.signal.aborted) status.value = 'Не удалось загрузить список субтитров.'
  } finally {
    loading.value = false
  }
})

async function uploadSubtitle(event: Event) {
  if (uploading.value || loading.value) return
  const form = event.currentTarget as HTMLFormElement
  const file = new FormData(form).get('subtitle')
  const language = uploadLanguage.value.toLowerCase()
  if (!(file instanceof File) || !file.name) return

  uploading.value = true
  status.value = ''
  try {
    const response = await fetch(subtitleURL(language), {
      method: 'POST',
      body: file,
      headers: { 'Content-Type': 'text/vtt' },
      signal: requestController.signal,
    })
    if (!response.ok) {
      status.value = (await response.text()).trim() || 'Не удалось загрузить файл субтитров.'
      return
    }
    if (!languages.value.includes(language)) {
      languages.value = [...languages.value, language].sort()
    }
    revisions.value[language] = (revisions.value[language] ?? 0) + 1
    status.value = `Субтитры сохранены (${languageLabel(language)}).`
    form.reset()
    uploadLanguage.value = ''
  } catch {
    if (!requestController.signal.aborted) status.value = 'Не удалось отправить файл субтитров.'
  } finally {
    uploading.value = false
  }
}

onUnmounted(() => requestController.abort())
</script>

<style scoped>
.subtitles {
  min-width: 0;
  margin: 0.75rem;
  padding: 0.75rem;
  border: 1px solid var(--color-border);
  border-radius: 0.5rem;
}

.subtitle-languages,
.subtitle-upload {
  display: flex;
  flex-wrap: wrap;
  align-items: end;
  gap: 0.75rem;
  margin-bottom: 0.75rem;
}

.subtitle-upload {
  margin-top: 0.5rem;
}

label {
  display: grid;
  gap: 0.25rem;
}

input,
select,
button {
  max-width: 100%;
  font: inherit;
}

summary {
  cursor: pointer;
}
</style>
