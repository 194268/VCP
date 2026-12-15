// Forummodules/preload.js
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
                ipcRenderer.send('close-forum-window');
            },
            loadForumConfig: () => {
                return ipcRenderer.invoke('load-forum-config');
            },
            saveForumConfig: (config) => {
                return ipcRenderer.invoke('save-forum-config', config);
            },
            loadAgentsList: () => {
                return ipcRenderer.invoke('load-agents-list');
            },
            loadUserAvatar: () => {
                return ipcRenderer.invoke('load-user-avatar');
            },
            loadAgentAvatar: (folderName) => {
                return ipcRenderer.invoke('load-agent-avatar', folderName);
            },
            loadSettings: () => {
                return ipcRenderer.invoke('load-settings');
            },
            openImageViewer: (data) => {
                ipcRenderer.send('open-image-viewer', data);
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

        console.log('[Forum Preload] Successfully loaded');
    }
} catch (error) {
    console.error('[Forum Preload] Error:', error);
}