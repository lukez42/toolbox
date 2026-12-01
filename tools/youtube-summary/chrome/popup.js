// YouTube Summary AI - Popup Script
console.log('🚀 Popup script loaded');

document.addEventListener('DOMContentLoaded', async () => {
  const apiKeyInput = document.getElementById('apiKey');
  const saveButton = document.getElementById('saveConfig');
  const statusDiv = document.getElementById('status');
  const summaryCountElement = document.getElementById('summaryCount');
  const timeSavedElement = document.getElementById('timeSaved');
  const openOptionsButton = document.getElementById('openOptions');

  // Load saved configuration and stats
  await loadConfiguration();
  await loadUsageStats();

  // Event listeners
  saveButton.addEventListener('click', saveConfiguration);

  if (openOptionsButton) {
    openOptionsButton.addEventListener('click', openOptionsPage);
  }

  // Allow Enter key to save
  apiKeyInput.addEventListener('keypress', (e) => {
    if (e.key === 'Enter') {
      saveConfiguration();
    }
  });

  async function loadConfiguration() {
    try {
      const result = await chrome.storage.sync.get(['geminiApiKey']);
      if (result.geminiApiKey) {
        // Show partial API key for security
        const maskedKey = '•'.repeat(20) + result.geminiApiKey.slice(-8);
        apiKeyInput.placeholder = `Current key: ${maskedKey}`;

        // Show success status
        showStatus('API key configured ✅', 'success');
      } else {
        showStatus('Please enter your Gemini API key', 'info');
      }
    } catch (error) {
      console.error('Error loading configuration:', error);
      showStatus('Error loading configuration', 'error');
    }
  }

  async function loadUsageStats() {
    try {
      const response = await chrome.runtime.sendMessage({ action: 'getUsageStats' });

      if (response.success) {
        const stats = response.stats;
        const summaryCount = stats.totalSummaries || 0;
        const timeSaved = stats.timeSaved || 0;

        if (summaryCountElement) {
          summaryCountElement.textContent = summaryCount;
        }

        if (timeSavedElement) {
          const hours = Math.floor(timeSaved / 60);
          const minutes = timeSaved % 60;

          if (hours > 0) {
            timeSavedElement.textContent = `${hours}h ${minutes}m`;
          } else {
            timeSavedElement.textContent = `${minutes}m`;
          }
        }
      }
    } catch (error) {
      console.error('Error loading usage stats:', error);

      // Fallback to local stats if available
      try {
        const localResult = await chrome.storage.local.get(['summaryCount', 'timeSaved']);
        if (summaryCountElement) {
          summaryCountElement.textContent = localResult.summaryCount || 0;
        }
        if (timeSavedElement) {
          const timeSaved = localResult.timeSaved || 0;
          const hours = Math.floor(timeSaved / 60);
          const minutes = timeSaved % 60;
          timeSavedElement.textContent = hours > 0 ? `${hours}h ${minutes}m` : `${minutes}m`;
        }
      } catch (fallbackError) {
        console.error('Error loading fallback stats:', fallbackError);
      }
    }
  }

  async function saveConfiguration() {
    const apiKey = apiKeyInput.value.trim();

    if (!apiKey) {
      showStatus('Please enter your Gemini API key', 'error');
      return;
    }

    // Basic validation of API key format for OpenRouter
    if (!apiKey.startsWith('sk-or-v1-') || apiKey.length < 40) {
      showStatus('Invalid API key format. OpenRouter keys start with "sk-or-v1-".', 'error');
      return;
    }

    try {
      // Show validating status
      showStatus('Validating API key...', 'info');
      saveButton.disabled = true;
      saveButton.textContent = 'Validating...';

      // Use background script to validate API key (avoids CORS issues)
      const response = await chrome.runtime.sendMessage({
        action: 'validateApiKey',
        apiKey: apiKey
      });

      if (response.valid) {
        // Save the API key
        await chrome.storage.sync.set({ geminiApiKey: apiKey });
        showStatus('API key saved successfully! 🎉', 'success');

        // Update placeholder
        setTimeout(() => {
          const maskedKey = '•'.repeat(20) + apiKey.slice(-8);
          apiKeyInput.value = '';
          apiKeyInput.placeholder = `Current key: ${maskedKey}`;
        }, 1500);
      } else {
        showStatus(`Invalid API key: ${response.error || 'Please check and try again.'}`, 'error');
      }
    } catch (error) {
      console.error('Error saving configuration:', error);
      showStatus('Error validating API key. Please try again.', 'error');
    } finally {
      saveButton.disabled = false;
      saveButton.textContent = 'Save API Key';
    }
  }

  function openOptionsPage() {
    chrome.runtime.openOptionsPage();
    window.close();
  }

  function showStatus(message, type) {
    if (!statusDiv) return;

    statusDiv.textContent = message;
    statusDiv.className = `status ${type}`;
    statusDiv.style.display = 'block';

    // Auto-hide after 5 seconds for non-error messages
    if (type !== 'error') {
      setTimeout(() => {
        statusDiv.style.display = 'none';
      }, 5000);
    }
  }

  // Check if we're on a YouTube video page and show relevant info
  async function checkCurrentTab() {
    try {
      const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
      const isYouTubeVideo = tab.url && tab.url.includes('youtube.com/watch');

      const currentPageInfo = document.getElementById('currentPageInfo');
      if (currentPageInfo) {
        if (isYouTubeVideo) {
          currentPageInfo.innerHTML = `
            <div class="current-page youtube">
              <span class="icon">🎥</span>
              <div class="page-info">
                <div class="page-title">YouTube Video Detected</div>
                <div class="page-subtitle">Click the AI Summary button on the page to analyze this video</div>
              </div>
            </div>
          `;
        } else {
          currentPageInfo.innerHTML = `
            <div class="current-page other">
              <span class="icon">📄</span>
              <div class="page-info">
                <div class="page-title">Not on YouTube</div>
                <div class="page-subtitle">Navigate to a YouTube video to use AI summarization</div>
              </div>
            </div>
          `;
        }
      }
    } catch (error) {
      console.error('Error checking current tab:', error);
    }
  }

  // Check current tab
  await checkCurrentTab();
});

// Handle messages from other parts of the extension
chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message.action === 'updatePopupStats') {
    loadUsageStats();
    sendResponse({ success: true });
  }
});