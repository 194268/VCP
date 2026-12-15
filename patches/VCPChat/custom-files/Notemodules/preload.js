// Notemodules/preload.js - 完整版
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
                ipcRenderer.send('close-notes-window');
            },
            readNotesTree: () => {
                return ipcRenderer.invoke('read-notes-tree');
            },
            writeTxtNote: (noteData) => {
                return ipcRenderer.invoke('write-txt-note', noteData);
            },
            deleteItem: (itemPath) => {
                return ipcRenderer.invoke('delete-item', itemPath);
            },
            createNoteFolder: (data) => {
                return ipcRenderer.invoke('create-note-folder', data);
            },
            renameItem: (data) => {
                return ipcRenderer.invoke('rename-item', data);
            },
            'notes:move-items': (data) => {
                return ipcRenderer.invoke('notes:move-items', data);
            },
            savePastedImageToFile: (imageData, noteId) => {
                return ipcRenderer.invoke('save-pasted-image-to-file', imageData, noteId);
            },
            getNotesRootDir: () => {
                return ipcRenderer.invoke('get-notes-root-dir');
            },
            copyNoteContent: (filePath) => {
                return ipcRenderer.invoke('copy-note-content', filePath);
            },
            openImageInNewWindow: (data) => {
                ipcRenderer.send('open-image-viewer', data);
            },
            scanNetworkNotes: () => {
                ipcRenderer.send('scan-network-notes');
            },
            onNetworkNotesScanned: (callback) => {
                ipcRenderer.on('network-notes-scanned', (event, networkTree) => callback(networkTree));
            },
            getCachedNetworkNotes: () => {
                return ipcRenderer.invoke('get-cached-network-notes');
            },
            searchNotes: (query) => {
                return ipcRenderer.invoke('search-notes', query);
            },
            loadSettings: () => {
                return ipcRenderer.invoke('load-settings');
            },
            getSelectionListenerStatus: () => {
                return ipcRenderer.invoke('get-selection-listener-status');
            },
            toggleSelectionListener: (enable) => {
                ipcRenderer.send('toggle-selection-listener', enable);
            },
            sendNotesWindowReady: () => {
                ipcRenderer.send('notes-window-ready');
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

        console.log('[Notes Preload] Successfully loaded');
    }
} catch (error) {
    console.error('[Notes Preload] Error:', error);
}