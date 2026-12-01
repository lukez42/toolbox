// YouTube Summary AI - Options Page Script
console.log('🚀 Options page script loaded');

// Load settings on page load
document.addEventListener('DOMContentLoaded', () => {
    console.log('Options page DOM loaded');

    // Load settings and stats
    loadSettings();

    // Set up event listeners
    setupEventListeners();
});

function setupEventListeners() {
    // API key validation button
    const validateButton = document.getElementById('validateApiKey');
    if (validateButton) {
        validateButton.addEventListener('click', validateAndSaveApiKey);
    }

    // Settings save button
    const saveSettingsButton = document.getElementById('saveSettings');
    if (saveSettingsButton) {
        saveSettingsButton.addEventListener('click', saveSettings);
    }

    // Export data button
    const exportButton = document.getElementById('exportData');
    if (exportButton) {
        exportButton.addEventListener('click', exportData);
    }

    // Clear data button
    const clearButton = document.getElementById('clearAllData');
    if (clearButton) {
        clearButton.addEventListener('click', clearAllData);
    }

    // Allow Enter key to save API key
    const apiKeyInput = document.getElementById('apiKey');
    if (apiKeyInput) {
        apiKeyInput.addEventListener('keypress', (e) => {
            if (e.key === 'Enter') {
                validateAndSaveApiKey();
            }
        });
    }

    console.log('Event listeners set up successfully');
}

async function loadSettings() {
    console.log('Loading settings...');
    try {
        const result = await chrome.storage.sync.get([
            'geminiApiKey',
            'summaryLength',
            'summaryLanguage',
            'autoSummarize',
            'selectedModel',
            'usageStats'
        ]);

        // Load API key (show masked version for security)
        const apiKeyInput = document.getElementById('apiKey');
        if (result.geminiApiKey && apiKeyInput) {
            // Show partial key for security
            const maskedKey = '•'.repeat(20) + result.geminiApiKey.slice(-8);
            apiKeyInput.placeholder = `Current key: ${maskedKey}`;
        }

        // Load other settings
        const selectedModel = document.getElementById('selectedModel');
        if (selectedModel) {
            selectedModel.value = result.selectedModel || 'google/gemini-2.5-flash';
        }

        const summaryLength = document.getElementById('summaryLength');
        if (summaryLength) {
            summaryLength.value = result.summaryLength || 'automatic'; // Default to automatic
        }

        const summaryLanguage = document.getElementById('summaryLanguage');
        if (summaryLanguage) {
            summaryLanguage.value = result.summaryLanguage || 'english';
        }

        const autoSummarize = document.getElementById('autoSummarize');
        if (autoSummarize) {
            autoSummarize.checked = result.autoSummarize || false;
        }

        // Load usage stats
        const stats = result.usageStats || { totalSummaries: 0, timeSaved: 0, lastUsed: null };

        const totalSummaries = document.getElementById('totalSummaries');
        if (totalSummaries) {
            totalSummaries.textContent = stats.totalSummaries || 0;
        }

        const timeSaved = document.getElementById('timeSaved');
        if (timeSaved) {
            timeSaved.textContent = stats.timeSaved || 0;
        }

        const lastUsed = document.getElementById('lastUsed');
        if (lastUsed) {
            lastUsed.textContent = stats.lastUsed ?
                new Date(stats.lastUsed).toLocaleDateString() : 'Never';
        }

        console.log('Settings loaded successfully');

    } catch (error) {
        console.error('Error loading settings:', error);
        showToast('Error loading settings: ' + error.message, 'error');
    }
}

async function validateAndSaveApiKey() {
    console.log('Validating and saving API key...');

    const apiKeyInput = document.getElementById('apiKey');
    const apiKey = apiKeyInput.value.trim();

    if (!apiKey) {
        showToast('Please enter an API key', 'error');
        return;
    }

    // Basic validation of API key format for OpenRouter
    if (!apiKey.startsWith('sk-or-v1-') || apiKey.length < 40) {
        showToast('Invalid API key format. OpenRouter keys start with "sk-or-v1-".', 'error');
        return;
    }

    showToast('Validating API key...', 'info');

    try {
        const response = await chrome.runtime.sendMessage({
            action: 'validateApiKey',
            apiKey: apiKey
        });

        if (response && response.valid) {
            await chrome.storage.sync.set({ geminiApiKey: apiKey });
            showToast('API key validated and saved successfully!', 'success');

            // Update placeholder
            setTimeout(() => {
                const maskedKey = '•'.repeat(20) + apiKey.slice(-8);
                apiKeyInput.value = '';
                apiKeyInput.placeholder = `Current key: ${maskedKey}`;
            }, 1500);
        } else {
            const errorMsg = response && response.error ? response.error : 'Unknown validation error';
            showToast('Invalid API key: ' + errorMsg, 'error');
        }
    } catch (error) {
        console.error('Error validating API key:', error);
        showToast('Error validating API key: ' + error.message, 'error');
    }
}

async function saveSettings() {
    console.log('Saving settings...');

    try {
        const summaryLength = document.getElementById('summaryLength');
        const summaryLanguage = document.getElementById('summaryLanguage');
        const autoSummarize = document.getElementById('autoSummarize');
        const selectedModel = document.getElementById('selectedModel');

        const settings = {
            summaryLength: summaryLength ? summaryLength.value : 'automatic',
            summaryLanguage: summaryLanguage ? summaryLanguage.value : 'english',
            autoSummarize: autoSummarize ? autoSummarize.checked : false,
            selectedModel: selectedModel ? selectedModel.value : 'google/gemini-2.5-flash'
        };

        await chrome.storage.sync.set(settings);
        showToast('Settings saved successfully!', 'success');

        console.log('Settings saved:', settings);
    } catch (error) {
        console.error('Error saving settings:', error);
        showToast('Error saving settings: ' + error.message, 'error');
    }
}

async function exportData() {
    console.log('Exporting data...');

    try {
        const response = await chrome.runtime.sendMessage({ action: 'exportData' });

        if (response && response.success) {
            showToast('Data export started! Check your downloads.', 'success');
        } else {
            showToast('Error exporting data', 'error');
        }
    } catch (error) {
        console.error('Error exporting data:', error);
        showToast('Error exporting data: ' + error.message, 'error');
    }
}

async function clearAllData() {
    console.log('Clearing all data...');

    if (!confirm('Are you sure you want to clear all extension data? This cannot be undone.')) {
        return;
    }

    try {
        const response = await chrome.runtime.sendMessage({ action: 'clearData' });

        if (response && response.success) {
            showToast('All data cleared successfully!', 'success');

            // Reset form elements
            const apiKeyInput = document.getElementById('apiKey');
            const summaryLength = document.getElementById('summaryLength');
            const summaryLanguage = document.getElementById('summaryLanguage');
            const autoSummarize = document.getElementById('autoSummarize');
            const selectedModel = document.getElementById('selectedModel');
            const totalSummaries = document.getElementById('totalSummaries');
            const timeSaved = document.getElementById('timeSaved');
            const lastUsed = document.getElementById('lastUsed');

            if (apiKeyInput) {
                apiKeyInput.value = '';
                apiKeyInput.placeholder = 'Enter your Gemini API key...';
            }
            if (summaryLength) summaryLength.value = 'automatic';
            if (summaryLanguage) summaryLanguage.value = 'english';
            if (autoSummarize) autoSummarize.checked = false;
            if (selectedModel) selectedModel.value = 'google/gemini-2.5-flash';
            if (totalSummaries) totalSummaries.textContent = '0';
            if (timeSaved) timeSaved.textContent = '0';
            if (lastUsed) lastUsed.textContent = 'Never';

            console.log('Data cleared and form reset');
        } else {
            showToast('Error clearing data', 'error');
        }
    } catch (error) {
        console.error('Error clearing data:', error);
        showToast('Error clearing data: ' + error.message, 'error');
    }
}

function showToast(message, type = 'info') {
    console.log(`Toast: ${type} - ${message}`);

    const toast = document.createElement('div');
    toast.textContent = message;
    toast.className = `toast-notification ${type}`;

    document.body.appendChild(toast);

    // Trigger the animation
    setTimeout(() => {
        toast.classList.add('show');
    }, 100);

    // Auto-hide after 3 seconds
    setTimeout(() => {
        toast.classList.remove('show');
        // Remove the element from the DOM after the animation completes
        setTimeout(() => {
            toast.remove();
        }, 300);
    }, 3000);
}

// Handle messages from background script
chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
    console.log('Options page received message:', message);

    if (message.action === 'settingsUpdated') {
        loadSettings();
        sendResponse({ success: true });
    }

    return true; // Keep message channel open
});

console.log('✅ Options page script setup complete');