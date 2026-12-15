// Memomodules/preload.js
const { ipcRenderer } = require('electron');

try {
    if (typeof window !== 'undefined') {
        window.electronAPI = {
            invoke: (channel, data) => {
                return ipcRenderer.invoke(channel, data);
            },
            send: (channel, data) => {
                ipcRenderer.send(channel, data);
            },
            on: (channel, func) => {
                ipcRenderer.on(channel, (event, ...args) => func(...args));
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
                ipcRenderer.send('close-memo-window');
            },
            loadMemoConfig: () => {
                return ipcRenderer.invoke('load-memo-config');
            },
            saveMemoConfig: (config) => {
                return ipcRenderer.invoke('save-memo-config', config);
            },
            loadSettings: () => {
                return ipcRenderer.invoke('load-settings');
            },
            loadForumConfig: () => {
                return ipcRenderer.invoke('load-forum-config');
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

        window.require = require;
        window.ipcRenderer = ipcRenderer;

        console.log('[Memo Preload] Successfully loaded');
    }
} catch (error) {
    console.error('[Memo Preload] Error:', error);
}