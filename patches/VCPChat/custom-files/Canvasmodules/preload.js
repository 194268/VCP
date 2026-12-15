// Canvasmodules/preload.js - 完整版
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
                ipcRenderer.send('close-canvas-window');
            },
            onCanvasLoadData: (callback) => {
                ipcRenderer.on('canvas-load-data', callback);
            },
            onCanvasFileChanged: (callback) => {
                ipcRenderer.on('canvas-file-changed', callback);
            },
            onLoadCanvasFileByPath: (callback) => {
                ipcRenderer.on('load-canvas-file-by-path', callback);
            },
            onExternalFileChanged: (callback) => {
                ipcRenderer.on('external-file-changed', callback);
            },
            onCanvasWindowClosed: (callback) => {
                ipcRenderer.on('canvas-window-closed', callback);
            },
            canvasReady: () => {
                ipcRenderer.send('canvas-ready');
            },
            saveCanvasFile: (data) => {
                return ipcRenderer.invoke('save-canvas-file', data);
            },
            createNewCanvas: () => {
                console.log('[Canvas Preload] Sending create-new-canvas event');
                ipcRenderer.send('create-new-canvas');
            },
            loadCanvasFile: (filePath) => {
                ipcRenderer.send('load-canvas-file', filePath);
            },
            copyCanvasFile: (filePath) => {
                ipcRenderer.send('copy-canvas-file', filePath);
            },
            deleteCanvasFile: (filePath) => {
                ipcRenderer.send('delete-canvas-file', filePath);
            },
            renameCanvasFile: (data) => {
                return ipcRenderer.invoke('rename-canvas-file', data);
            },
            getLatestCanvasContent: () => {
                return ipcRenderer.invoke('get-latest-canvas-content');
            },
            executePythonCode: (code) => {
                return ipcRenderer.invoke('execute-python-code', code);
            },
            openTextInNewWindow: (content, title, theme) => {
                return ipcRenderer.invoke('display-text-content-in-viewer', content, title, theme);
            },
            getTextContent: (filePath) => {
                return ipcRenderer.invoke('get-text-content', filePath);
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

        console.log('[Canvas Preload] Successfully loaded');
    }
} catch (error) {
    console.error('[Canvas Preload] Error:', error);
}