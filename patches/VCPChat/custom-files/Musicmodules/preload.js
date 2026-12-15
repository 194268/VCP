// Musicmodules/preload.js - 完整版，适配 contextIsolation: false
const { ipcRenderer } = require('electron');

try {
    if (typeof window !== 'undefined') {
        window.electronAPI = {
            invoke: (channel, data) => {
                return ipcRenderer.invoke(channel, data);
            },
            onThemeUpdated: (callback) => {
                ipcRenderer.on('theme-updated', (event, theme) => callback(theme));
            },
            getCurrentTheme: () => {
                return ipcRenderer.invoke('get-current-theme');
            },
            maximizeWindow: () => {
                ipcRenderer.send('maximize-window');
            },
            unmaximizeWindow: () => {
                ipcRenderer.send('unmaximize-window');
            },
            minimizeWindow: () => {
                ipcRenderer.send('minimize-window');
            },
            closeWindow: () => {
                ipcRenderer.send('close-music-window');
            }
        };

        window.electron = {
            send: (channel, data) => {
                ipcRenderer.send(channel, data);
            },
            invoke: (channel, data) => {
                return ipcRenderer.invoke(channel, data);
            },
            on: (channel, func) => {
                ipcRenderer.on(channel, (event, ...args) => func(...args));
            }
        };

        // 也暴露 require 和 ipcRenderer 以便直接使用
        window.require = require;
        window.ipcRenderer = ipcRenderer;

        console.log('[Music Preload] Successfully loaded with full API');
    }
} catch (error) {
    console.error('[Music Preload] Error:', error);
}