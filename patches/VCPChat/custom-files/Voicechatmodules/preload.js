// Voicechatmodules/preload.js
const { ipcRenderer } = require('electron');

// When contextIsolation is false and nodeIntegration is true,
// we can directly expose to window object
window.electronAPI = {
    // Voice Chat specific
    onVoiceChatData: (callback) => ipcRenderer.on('voice-chat-data', (_event, data) => callback(data)),

    // Settings
    loadSettings: () => ipcRenderer.invoke('load-settings'),

    // Agents
    getAgentConfig: (agentId) => ipcRenderer.invoke('get-agent-config', agentId),

    // Topic related
    createNewTopicForAgent: (agentId, topicName) => ipcRenderer.invoke('create-new-topic-for-agent', agentId, topicName),
    saveAgentTopicTitle: (agentId, topicId, newTitle) => ipcRenderer.invoke('save-agent-topic-title', agentId, topicId, newTitle),

    // Chat History
    saveChatHistory: (agentId, topicId, history) => ipcRenderer.invoke('save-chat-history', agentId, topicId, history),

    // VCP Communication
    sendToVCP: (vcpUrl, vcpApiKey, messages, modelConfig, messageId, isGroupCall, context) => ipcRenderer.invoke('send-to-vcp', vcpUrl, vcpApiKey, messages, modelConfig, messageId, isGroupCall, context),
    onVCPStreamEvent: (callback) => ipcRenderer.on('vcp-stream-event', (_event, eventData) => callback(eventData)),

    // Sovits TTS
    sovitsSpeak: (options) => ipcRenderer.send('sovits-speak', options),
    onPlayTtsAudio: (callback) => ipcRenderer.on('play-tts-audio', (_event, data) => callback(data)),
    onStopTtsAudio: (callback) => ipcRenderer.on('stop-tts-audio', (_event) => callback()),

    // Speech Recognition
    startSpeechRecognition: () => ipcRenderer.send('start-speech-recognition'),
    stopSpeechRecognition: () => ipcRenderer.send('stop-speech-recognition'),
    onSpeechRecognitionResult: (callback) => ipcRenderer.on('speech-recognition-result', (_event, text) => callback(text)),

    // Theme
    onThemeUpdated: (callback) => ipcRenderer.on('theme-updated', (_event, theme) => callback(theme)),
};

console.log('[VoiceChat Preload] electronAPI exposed successfully');