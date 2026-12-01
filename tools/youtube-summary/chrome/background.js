// YouTube Summary AI - Background Service Worker
console.log('🚀 YouTube Summary AI background script loaded');

// Handle extension installation
chrome.runtime.onInstalled.addListener((details) => {
  console.log('Extension installed:', details);

  if (details.reason === 'install') {
    // Set default settings on first install
    chrome.storage.sync.set({
      summaryLength: 'medium',
      autoSummarize: false,
      summaryLanguage: 'english',
      usageStats: {
        totalSummaries: 0,
        timeSaved: 0,
        lastUsed: null
      }
    });

    // Open welcome page or popup
    chrome.tabs.create({
      url: chrome.runtime.getURL('popup.html')
    });
  }
});

// Handle messages from content script and popup
chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  console.log('Background received message:', message);

  switch (message.action) {
    case 'updateUsageStats':
      handleUpdateUsageStats(message, sendResponse);
      return true; // Keep message channel open for async response

    case 'getUsageStats':
      handleGetUsageStats(sendResponse);
      return true;

    case 'openPopup':
      handleOpenPopup();
      break;

    case 'openOptionsPage':
      handleOpenOptionsPage();
      break;

    case 'validateApiKey':
      handleValidateApiKey(message.apiKey, sendResponse);
      return true;

    case 'clearData':
      handleClearData(sendResponse);
      return true;

    case 'exportData':
      handleExportData(sendResponse);
      return true;

    case 'getVideoInfo':
      handleGetVideoInfo(message.videoId, sendResponse);
      return true;

    default:
      console.log('Unknown message action:', message.action);
      sendResponse({ error: 'Unknown action' });
  }
});

// Update usage statistics
async function handleUpdateUsageStats(message, sendResponse) {
  try {
    const result = await chrome.storage.sync.get(['usageStats']);
    const currentStats = result.usageStats || {
      totalSummaries: 0,
      timeSaved: 0,
      lastUsed: null
    };

    const updatedStats = {
      totalSummaries: currentStats.totalSummaries + 1,
      timeSaved: currentStats.timeSaved + (message.timeSaved || 5),
      lastUsed: new Date().toISOString()
    };

    await chrome.storage.sync.set({ usageStats: updatedStats });

    console.log('Usage stats updated:', updatedStats);
    sendResponse({ success: true, stats: updatedStats });
  } catch (error) {
    console.error('Error updating usage stats:', error);
    sendResponse({ error: error.message });
  }
}

// Get usage statistics
async function handleGetUsageStats(sendResponse) {
  try {
    const result = await chrome.storage.sync.get(['usageStats']);
    const stats = result.usageStats || {
      totalSummaries: 0,
      timeSaved: 0,
      lastUsed: null
    };

    sendResponse({ success: true, stats });
  } catch (error) {
    console.error('Error getting usage stats:', error);
    sendResponse({ error: error.message });
  }
}

// Open extension popup
function handleOpenPopup() {
  // For MV3, we can't directly open popup, but we can open it as a new window
  chrome.windows.create({
    url: chrome.runtime.getURL('popup.html'),
    type: 'popup',
    width: 400,
    height: 600
  });
}

// Open options page
function handleOpenOptionsPage() {
  chrome.runtime.openOptionsPage();
}

// Validate API key
async function handleValidateApiKey(apiKey, sendResponse) {
  try {
    if (!apiKey) {
      sendResponse({ valid: false, error: 'API key is required' });
      return;
    }

    // Test the API key with a simple request
    const response = await fetch('https://openrouter.ai/api/v1/chat/completions', {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
        'HTTP-Referer': 'https://github.com/lukez42/youtube-summary',
        'X-Title': 'YouTube Summary AI'
      },
      body: JSON.stringify({
        model: 'amazon/nova-2-lite-v1:free',
        messages: [{
          role: 'user',
          content: 'Hello'
        }],
        max_tokens: 5
      })
    });

    if (response.ok) {
      sendResponse({ valid: true });
    } else {
      const errorData = await response.json().catch(() => ({}));
      sendResponse({
        valid: false,
        error: `Invalid API key: ${errorData.error?.message || 'Authentication failed'}`
      });
    }
  } catch (error) {
    console.error('API key validation error:', error);
    sendResponse({ valid: false, error: 'Network error during validation' });
  }
}

// Clear all extension data
async function handleClearData(sendResponse) {
  try {
    await chrome.storage.sync.clear();
    await chrome.storage.local.clear();

    // Reset to default settings
    await chrome.storage.sync.set({
      summaryLength: 'medium',
      autoSummarize: false,
      summaryLanguage: 'english',
      usageStats: {
        totalSummaries: 0,
        timeSaved: 0,
        lastUsed: null
      }
    });

    console.log('All extension data cleared');
    sendResponse({ success: true });
  } catch (error) {
    console.error('Error clearing data:', error);
    sendResponse({ error: error.message });
  }
}

// Export user data
async function handleExportData(sendResponse) {
  try {
    const syncData = await chrome.storage.sync.get(null);
    const localData = await chrome.storage.local.get(null);

    const exportData = {
      exportDate: new Date().toISOString(),
      version: chrome.runtime.getManifest().version,
      syncData,
      localData
    };

    // Create downloadable blob
    const blob = new Blob([JSON.stringify(exportData, null, 2)], {
      type: 'application/json'
    });
    const url = URL.createObjectURL(blob);

    // Download the file
    chrome.downloads.download({
      url: url,
      filename: `youtube-summary-ai-export-${new Date().toISOString().split('T')[0]}.json`,
      saveAs: true
    });

    sendResponse({ success: true });
  } catch (error) {
    console.error('Error exporting data:', error);
    sendResponse({ error: error.message });
  }
}

// Get video information (helper function)
async function handleGetVideoInfo(videoId, sendResponse) {
  try {
    // This would typically fetch video metadata
    // For now, just return basic info
    sendResponse({
      success: true,
      videoId,
      // You could add more video info here if needed
    });
  } catch (error) {
    console.error('Error getting video info:', error);
    sendResponse({ error: error.message });
  }
}

// Handle browser action click (when user clicks extension icon)
chrome.action.onClicked.addListener((tab) => {
  console.log('Extension icon clicked on tab:', tab.id);

  // Check if we're on a YouTube video page
  if (tab.url && tab.url.includes('youtube.com/watch')) {
    // Inject content script if not already injected
    chrome.scripting.executeScript({
      target: { tabId: tab.id },
      files: ['content.js']
    }).catch(error => {
      console.log('Content script already injected or error:', error);
    });
  } else {
    // Open popup for non-YouTube pages
    handleOpenPopup();
  }
});

// Context menu setup (optional - for right-click functionality)
chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({
    id: 'summarize-video',
    title: 'Summarize this video with AI',
    contexts: ['page'],
    documentUrlPatterns: ['*://www.youtube.com/watch*']
  });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId === 'summarize-video') {
    // Send message to content script to trigger summary
    chrome.tabs.sendMessage(tab.id, { action: 'triggerSummary' }).catch(error => {
      console.log('Could not send message to content script:', error);
      // Try injecting content script first
      chrome.scripting.executeScript({
        target: { tabId: tab.id },
        files: ['content.js']
      }).then(() => {
        // Try sending message again after a delay
        setTimeout(() => {
          chrome.tabs.sendMessage(tab.id, { action: 'triggerSummary' });
        }, 1000);
      });
    });
  }
});

// Web Navigation listener (for better YouTube SPA handling)
chrome.webNavigation.onHistoryStateUpdated.addListener((details) => {
  if (details.url.includes('youtube.com/watch')) {
    // YouTube navigation detected, notify content script
    chrome.tabs.sendMessage(details.tabId, {
      action: 'youtubeNavigation',
      url: details.url
    }).catch(error => {
      // Content script might not be injected yet, that's okay
      console.log('Navigation message not sent:', error);
    });
  }
});

// Error handling for unhandled promise rejections
self.addEventListener('unhandledrejection', event => {
  console.error('Unhandled promise rejection in background script:', event.reason);
});

// Cleanup when extension is disabled/unloaded
chrome.runtime.onSuspend.addListener(() => {
  console.log('Background script suspending...');
});

console.log('✅ Background script setup complete');