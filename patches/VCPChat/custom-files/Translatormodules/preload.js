// Translatormodules/preload.js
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
                ipcRenderer.send('close-translator-window');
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

        console.log('[Translator Preload] Successfully loaded');
    }
} catch (error) {
    console.error('[Translator Preload] Error:', error);
}