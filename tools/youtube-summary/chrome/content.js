class YouTubeSummaryAI {
  constructor() {
    this.isInitialized = false;
    this.summaryPanel = null;
    this.currentVideoId = null;
    this.summaryButton = null;
    this.buttonSearchTimeout = null;
    this.init();
  }

  init() {
    if (this.isInitialized) return;

    // Wait for page to be ready
    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', () => this.setup());
    } else {
      this.setup();
    }
  }

  setup() {
    // Check if we're on a video page
    if (!this.isVideoPage()) return;

    this.currentVideoId = this.getVideoId();
    if (!this.currentVideoId) return;

    // Add summary button to YouTube interface
    this.addSummaryButton();

    // Listen for navigation changes (YouTube is SPA)
    this.setupNavigationListener();

    // FIX: Add logic to check for and trigger auto-summarization
    this.handleAutoSummarize();

    this.isInitialized = true;
    console.log('✅ YouTube Summary AI initialized for video:', this.currentVideoId);
  }

  // FIX: New function to handle the auto-summarize feature
  async handleAutoSummarize() {
    try {
      const result = await chrome.storage.sync.get(['autoSummarize']);
      if (result.autoSummarize) {
        console.log('Auto-summarize is enabled. Triggering summary.');
        // Use a small delay to ensure the UI is ready
        setTimeout(() => {
          this.toggleSummaryPanel();
        }, 1000);
      }
    } catch (error) {
      console.error('Error handling auto-summarize:', error);
    }
  }

  isVideoPage() {
    return window.location.pathname === '/watch' && window.location.search.includes('v=');
  }

  getVideoId() {
    const urlParams = new URLSearchParams(window.location.search);
    return urlParams.get('v');
  }

  addSummaryButton() {
    // Remove existing button if present
    if (this.summaryButton) {
      this.summaryButton.remove();
    }

    // Clear any existing search timeout
    if (this.buttonSearchTimeout) {
      clearTimeout(this.buttonSearchTimeout);
      this.buttonSearchTimeout = null;
    }

    // Wait for YouTube's UI to load and find the right container
    const maxAttempts = 30;
    let attempts = 0;

    const findContainer = () => {
      attempts++;

      console.log(`Attempt ${attempts}: Looking for button container...`);

      // First, try to place it in the sidebar like other extensions (HARPA style)
      let targetContainer = document.querySelector('#secondary ytd-watch-next-secondary-results-renderer');

      if (targetContainer) {
        console.log('Found secondary results container - placing button like HARPA');
        this.createSidebarButton(targetContainer);
        return;
      }

      // Fallback: Try original locations
      const possibleContainers = [
        '#secondary #items',
        '#secondary-inner',
        '#secondary',
        // Video actions area (below video)
        '#actions ytd-menu-renderer',
        '#actions.ytd-watch-metadata',
        '#actions',
        '#menu-container',
        '#actions-inner #menu-container',
        '#actions #menu-container',
        '.ytd-video-primary-info-renderer #menu-container',
        '.ytd-menu-renderer',
        // Fallback selectors
        '#top-level-buttons-computed',
        '#info #menu-container',
        'ytd-watch-metadata #actions',
        '.ytd-watch-metadata'
      ];

      for (const selector of possibleContainers) {
        targetContainer = document.querySelector(selector);
        if (targetContainer) {
          console.log(`Found container with selector: ${selector}`);
          this.createSummaryButton(targetContainer);
          return;
        }
      }

      if (attempts < maxAttempts) {
        console.log(`Container not found. Retrying in 1 second... (${attempts}/${maxAttempts})`);
        this.buttonSearchTimeout = setTimeout(findContainer, 1000);
      } else {
        console.log('Max attempts reached, creating floating button...');
        this.createFloatingButton();
      }
    };

    // Start looking for container after a short delay
    this.buttonSearchTimeout = setTimeout(findContainer, 2000);
  }

  createSidebarButton(container) {
    this.summaryButton = document.createElement('div');
    this.summaryButton.className = 'summary-ai-action';
    this.summaryButton.style.cssText = `
      display: flex !important;
      align-items: center !important;
      white-space: nowrap !important;
      gap: 8px !important;
      width: fit-content !important;
      height: 32px !important;
      padding: 0 12px !important;
      margin: 0 0 8px 0 !important;
      font-size: 14px !important;
      font-weight: 500 !important;
      line-height: 32px !important;
      color: #fff !important;
      background: linear-gradient(135deg, #667eea 0%, #764ba2 100%) !important;
      border-radius: 8px !important;
      cursor: pointer !important;
      transition: all 0.15s ease !important;
      user-select: none !important;
      z-index: 9999 !important;
      box-shadow: 0 2px 8px rgba(102, 126, 234, 0.3) !important;
    `;

    this.summaryButton.innerHTML = `
      <svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor" style="display: block; margin: 0 !important; flex-shrink: 0;">
        <path d="M9,5V9H21V5M9,19H21V15H9M9,14H21V10H9M4,9H8L6,7M4,19H8L6,17M4,14H8L6,12"/>
      </svg>
      <div style="display: block; line-height: 30px;">AI SUMMARY</div>
    `;

    this.summaryButton.addEventListener('click', (e) => {
      e.preventDefault();
      e.stopPropagation();
      this.toggleSummaryPanel();
    });

    this.summaryButton.addEventListener('mouseenter', () => {
      this.summaryButton.style.filter = 'brightness(120%)';
      this.summaryButton.style.transform = 'translateY(-1px)';
    });

    this.summaryButton.addEventListener('mouseleave', () => {
      this.summaryButton.style.filter = 'brightness(100%)';
      this.summaryButton.style.transform = 'translateY(0)';
    });

    // Insert at the beginning of the container (before other extension buttons)
    container.insertBefore(this.summaryButton, container.firstChild);
    console.log('✅ Sidebar AI Summary button added to YouTube interface');
  }

  createSummaryButton(container) {
    this.summaryButton = document.createElement('button');
    this.summaryButton.className = 'summary-ai-button';
    this.summaryButton.style.cssText = `
      display: inline-flex !important;
      align-items: center !important;
      gap: 8px !important;
      padding: 10px 16px !important;
      background: linear-gradient(135deg, #667eea 0%, #764ba2 100%) !important;
      color: white !important;
      border: none !important;
      border-radius: 20px !important;
      cursor: pointer !important;
      font-size: 14px !important;
      font-weight: 500 !important;
      margin: 8px !important;
      transition: all 0.3s ease !important;
      font-family: Roboto, Arial, sans-serif !important;
      white-space: nowrap !important;
      text-decoration: none !important;
      box-shadow: 0 2px 8px rgba(102, 126, 234, 0.3) !important;
      z-index: 1000 !important;
      position: relative !important;
    `;

    this.summaryButton.innerHTML = `
      <svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" style="flex-shrink: 0;">
        <path d="M9,5V9H21V5M9,19H21V15H9M9,14H21V10H9M4,9H8L6,7M4,19H8L6,17M4,14H8L6,12"/>
      </svg>
      <span>AI Summary</span>
    `;

    this.summaryButton.addEventListener('click', (e) => {
      e.preventDefault();
      e.stopPropagation();
      this.toggleSummaryPanel();
    });

    this.summaryButton.addEventListener('mouseenter', () => {
      this.summaryButton.style.transform = 'translateY(-2px)';
      this.summaryButton.style.boxShadow = '0 4px 16px rgba(102, 126, 234, 0.4)';
    });

    this.summaryButton.addEventListener('mouseleave', () => {
      this.summaryButton.style.transform = 'translateY(0)';
      this.summaryButton.style.boxShadow = '0 2px 8px rgba(102, 126, 234, 0.3)';
    });

    // Insert button into YouTube's interface
    container.appendChild(this.summaryButton);
    console.log('✅ AI Summary button added to YouTube interface');
  }

  createFloatingButton() {
    console.log('Creating floating button as fallback...');

    this.summaryButton = document.createElement('button');
    this.summaryButton.className = 'summary-ai-button summary-ai-floating';
    this.summaryButton.style.cssText = `
      position: fixed !important;
      top: 150px !important;
      right: 20px !important;
      display: inline-flex !important;
      align-items: center !important;
      gap: 8px !important;
      padding: 12px 18px !important;
      background: linear-gradient(135deg, #667eea 0%, #764ba2 100%) !important;
      color: white !important;
      border: none !important;
      border-radius: 25px !important;
      cursor: pointer !important;
      font-size: 14px !important;
      font-weight: 600 !important;
      transition: all 0.3s ease !important;
      font-family: Roboto, Arial, sans-serif !important;
      white-space: nowrap !important;
      text-decoration: none !important;
      box-shadow: 0 4px 20px rgba(102, 126, 234, 0.4) !important;
      z-index: 99999 !important;
      backdrop-filter: blur(10px) !important;
    `;

    this.summaryButton.innerHTML = `
      <svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" style="flex-shrink: 0;">
        <path d="M9,5V9H21V5M9,19H21V15H9M9,14H21V10H9M4,9H8L6,7M4,19H8L6,17M4,14H8L6,12"/>
      </svg>
      <span>AI Summary</span>
    `;

    this.summaryButton.addEventListener('click', (e) => {
      e.preventDefault();
      e.stopPropagation();
      this.toggleSummaryPanel();
    });

    this.summaryButton.addEventListener('mouseenter', () => {
      this.summaryButton.style.transform = 'translateY(-3px) scale(1.05)';
      this.summaryButton.style.boxShadow = '0 6px 25px rgba(102, 126, 234, 0.5)';
    });

    this.summaryButton.addEventListener('mouseleave', () => {
      this.summaryButton.style.transform = 'translateY(0) scale(1)';
      this.summaryButton.style.boxShadow = '0 4px 20px rgba(102, 126, 234, 0.4)';
    });

    // Add to page
    document.body.appendChild(this.summaryButton);
    console.log('✅ Floating AI Summary button added to page');
  }

  async toggleSummaryPanel() {
    // Prevent opening multiple panels if one already exists
    if (document.querySelector('.summary-ai-panel')) {
      console.log('Summary panel already open or opening.');
      return;
    }

    if (this.summaryPanel) {
      this.summaryPanel.remove();
      this.summaryPanel = null;
      return;
    }

    this.createSummaryPanel();
    await this.generateSummary();
  }

  createSummaryPanel() {
    this.summaryPanel = document.createElement('div');
    this.summaryPanel.className = 'summary-ai-panel';
    this.summaryPanel.innerHTML = `
      <div class="summary-header">
        <div class="summary-title">
          <svg width="24" height="24" viewBox="0 0 24 24" fill="currentColor">
            <path d="M12,2A2,2 0 0,1 14,4C14,4.74 13.6,5.39 13,5.73V7H14A7,7 0 0,1 21,14H22A1,1 0 0,1 23,15V18A1,1 0 0,1 22,19H21V20A2,2 0 0,1 19,22H5A2,2 0 0,1 3,20V19H2A1,1 0 0,1 1,18V15A1,1 0 0,1 2,14H3A7,7 0 0,1 10,7H11V5.73C10.4,5.39 10,4.74 10,4A2,2 0 0,1 12,2M7.5,13A2.5,2.5 0 0,0 5,15.5A2.5,2.5 0 0,0 7.5,18A2.5,2.5 0 0,0 10,15.5A2.5,2.5 0 0,0 7.5,13M16.5,13A2.5,2.5 0 0,0 14,15.5A2.5,2.5 0 0,0 16.5,18A2.5,2.5 0 0,0 19,15.5A2.5,2.5 0 0,0 16.5,13Z"/>
          </svg>
          <h3>AI Video Summary</h3>
        </div>
        <button class="close-btn" onclick="this.closest('.summary-ai-panel').remove()">×</button>
      </div>
      <div class="summary-content">
        <div class="summary-content-inner">
          <div class="loading-container">
          <div class="loading-spinner"></div>
          <p class="loading-text">Analyzing video content with Google Gemini AI...</p>
          <div class="loading-steps">
            <div class="step active">📹 Extracting video data</div>
            <div class="step">🧠 Processing with AI</div>
            <div class="step">📝 Generating summary</div>
          </div>
                    </div>
        </div>
      </div>
      <div class="summary-footer" style="display: none;">
        <button class="action-btn copy-btn">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor">
            <path d="M19,21H8V7H19M19,5H8A2,2 0 0,0 6,7V21A2,2 0 0,0 8,23H19A2,2 0 0,0 21,21V7A2,2 0 0,0 19,5M16,1H4A2,2 0 0,0 2,3V17H4V3H16V1Z"/>
          </svg>
          Copy Summary
        </button>
        <button class="action-btn regenerate-btn">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor">
            <path d="M17.65,6.35C16.2,4.9 14.21,4 12,4A8,8 0 0,0 4,12A8,8 0 0,0 12,20C15.73,20 18.84,17.45 19.73,14H17.65C16.83,16.33 14.61,18 12,18A6,6 0 0,1 6,12A6,6 0 0,1 12,6C13.66,6 15.14,6.69 16.22,7.78L13,11H20V4L17.65,6.35Z"/>
          </svg>
          Regenerate
        </button>
        <button class="action-btn share-btn">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor">
            <path d="M18,16.08C17.24,16.08 16.56,16.38 16.04,16.85L8.91,12.7C8.96,12.47 9,12.24 9,12C9,11.76 8.96,11.53 8.91,11.3L15.96,7.19C16.5,7.69 17.21,8 18,8A3,3 0 0,0 21,5A3,3 0 0,0 18,2A3,3 0 0,0 15,5C15,5.24 15.04,5.47 15.09,5.7L8.04,9.81C7.5,9.31 6.79,9 6,9A3,3 0 0,0 3,12A3,3 0 0,0 6,15C6.79,15 7.5,14.69 8.04,14.19L15.16,18.34C15.11,18.55 15.08,18.77 15.08,19C15.08,20.61 16.39,21.91 18,21.91C19.61,21.91 20.92,20.61 20.92,19A2.92,2.92 0 0,0 18,16.08Z"/>
          </svg>
          Share
        </button>
      </div>
    `;

    // Insert panel into YouTube page
    const targetLocation = document.querySelector('#secondary') ||
      document.querySelector('#secondary-inner') ||
      document.querySelector('#columns #primary');

    if (targetLocation) {
      targetLocation.insertBefore(this.summaryPanel, targetLocation.firstChild);
    } else {
      // Fallback: insert after video player
      const player = document.querySelector('#movie_player') || document.querySelector('#player');
      if (player && player.parentNode) {
        player.parentNode.insertBefore(this.summaryPanel, player.nextSibling);
      }
    }

    console.log('✅ Summary panel created');
  }

  // This function now orchestrates the data extraction, UI setup, streaming, and finalization
  async generateSummary() {
    try {
      this.updateLoadingStep(0); // "Extracting video data"
      const videoData = await this.extractVideoData();

      this.updateLoadingStep(1); // "Processing with AI"

      // Setup the UI shell for the summary and get the element to stream text into
      const summaryTargetElement = this.displaySummaryShell(videoData);

      this.updateLoadingStep(2); // "Generating summary"

      // Call the streaming API function and get the final summary text
      const fullSummaryText = await this.callGeminiAPIAndStream(videoData, summaryTargetElement);

      // Finalize the UI by showing the footer and adding event listeners
      this.finalizeSummaryUI(fullSummaryText, videoData);

      // Update usage stats
      this.updateUsageStats(5);

    } catch (error) {
      console.error('Error generating summary:', error);
      this.displayError(error.message);
    }
  }

  updateLoadingStep(stepIndex) {
    const steps = this.summaryPanel.querySelectorAll('.step');
    steps.forEach((step, index) => {
      step.classList.toggle('active', index <= stepIndex);
    });
  }

  async extractVideoData() {
    // Get video title
    const titleElement = document.querySelector('h1.ytd-watch-metadata yt-formatted-string') ||
      document.querySelector('.title.style-scope.ytd-video-primary-info-renderer') ||
      document.querySelector('h1.title') ||
      document.querySelector('[class*="title"]');
    const title = titleElement?.textContent?.trim() || 'Unknown Title';

    // Get video description
    const descElement = document.querySelector('#description-text') ||
      document.querySelector('.description') ||
      document.querySelector('#watch-description-text') ||
      document.querySelector('[class*="description"]');
    const description = descElement?.textContent?.trim() || '';

    // Get video duration
    const durationElement = document.querySelector('.ytp-time-duration') ||
      document.querySelector('.video-stream.html5-main-video');
    let duration = durationElement?.textContent?.trim() || '';

    // Try to get duration from video element if text not available
    if (!duration) {
      const videoElement = document.querySelector('video');
      if (videoElement && videoElement.duration) {
        const mins = Math.floor(videoElement.duration / 60);
        const secs = Math.floor(videoElement.duration % 60);
        duration = `${mins}:${secs.toString().padStart(2, '0')}`;
      }
    }

    // Get channel name
    const channelElement = document.querySelector('#channel-name a') ||
      document.querySelector('.ytd-channel-name a') ||
      document.querySelector('#owner-name a') ||
      document.querySelector('[class*="channel"]');
    const channel = channelElement?.textContent?.trim() || '';

    // Get view count
    const viewsElement = document.querySelector('#info .view-count') ||
      document.querySelector('.view-count') ||
      document.querySelector('[class*="view"]');
    const views = viewsElement?.textContent?.trim() || '';

    // Try to extract transcript/captions
    let transcript = '';
    try {
      transcript = await this.extractTranscript();
    } catch (e) {
      console.log('Could not extract transcript:', e);
    }

    return {
      videoId: this.currentVideoId,
      title,
      description: description.substring(0, 1000), // Limit description length
      duration,
      channel,
      views,
      transcript: transcript, // Limit transcript length
      url: window.location.href
    };
  }

  async extractTranscript() {
    return new Promise((resolve) => {
      // Look for transcript button
      const transcriptButton = document.querySelector('[aria-label*="transcript" i]') ||
        document.querySelector('[aria-label*="Show transcript" i]') ||
        document.querySelector('button[aria-label*="captions" i]');

      if (!transcriptButton) {
        resolve('');
        return;
      }

      // Click transcript button
      transcriptButton.click();

      // Wait for transcript to load
      setTimeout(() => {
        const transcriptContainer = document.querySelector('#segments-container') ||
          document.querySelector('.ytd-transcript-segment-list-renderer');

        if (transcriptContainer) {
          const segments = transcriptContainer.querySelectorAll('.segment-text');
          const transcript = Array.from(segments)
            .map(segment => segment.textContent?.trim())
            .filter(text => text)
            .join(' ');

          resolve(transcript);
        } else {
          resolve('');
        }
      }, 2000);
    });
  }

  // New function to handle real-time streaming from the OpenRouter API
  async callGeminiAPIAndStream(videoData, targetElement) {
    const result = await chrome.storage.sync.get(['geminiApiKey', 'summaryLength', 'summaryLanguage', 'selectedModel']);
    const apiKey = result.geminiApiKey;

    if (!apiKey) {
      throw new Error('Please set your OpenRouter API key in the extension settings');
    }

    const settings = {
      summaryLength: result.summaryLength || 'automatic', // Default to automatic
      summaryLanguage: result.summaryLanguage || 'english',
      model: result.selectedModel || 'google/gemini-2.5-flash'
    };

    const prompt = this.createGeminiPrompt(videoData, settings);

    // Adjust max tokens based on selected length
    const tokenLimits = {
      short: 150,
      medium: 300,
      long: 600,
      automatic: 800
    };
    const maxTokens = tokenLimits[settings.summaryLength] || 800;

    // Use OpenRouter API
    const response = await fetch('https://openrouter.ai/api/v1/chat/completions', {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
        'HTTP-Referer': window.location.origin,
        'X-Title': 'YouTube Summary AI'
      },
      body: JSON.stringify({
        model: settings.model,
        messages: [{
          role: 'user',
          content: prompt
        }],
        stream: true,
        temperature: 0.7,
        top_p: 0.95,
        max_tokens: maxTokens
      })
    });

    if (!response.ok) {
      const errorData = await response.json().catch(() => ({}));
      throw new Error(`API error: ${response.status} - ${errorData.error?.message || 'Unknown error'}`);
    }

    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let accumulatedText = "";

    while (true) {
      const { value, done } = await reader.read();
      if (done) break;

      const chunk = decoder.decode(value);
      const lines = chunk.split('\n');

      for (const line of lines) {
        if (line.startsWith('data: ')) {
          const dataStr = line.substring(6).trim();
          if (dataStr === '[DONE]') break;

          try {
            const parsed = JSON.parse(dataStr);
            const textPart = parsed.choices[0]?.delta?.content;
            if (textPart) {
              accumulatedText += textPart;
              targetElement.innerHTML = this.formatSummary(accumulatedText);
              // Auto-scroll to the bottom as new text appears
              if (targetElement.closest('.summary-scrollable')) {
                targetElement.closest('.summary-scrollable').scrollTop = targetElement.closest('.summary-scrollable').scrollHeight;
              }
            }
          } catch (e) {
            console.warn('Could not parse JSON chunk from stream:', dataStr, e);
          }
        }
      }
    }

    return accumulatedText; // Return the final complete summary
  }

  /**
   * MODIFIED: This function now creates a dynamic prompt based on the summary setting.
   */
  createGeminiPrompt(videoData, settings) {
    const summaryMode = settings.summaryLength || 'automatic';
    let promptInstructions = {};

    if (summaryMode === 'automatic') {
      // Use the flexible, principle-based instructions for automatic mode
      promptInstructions = {
        keyPoints: "List the most important points as bullet points. The number of points should be proportional to the video's length (e.g., 2-3 for a short video, more for a longer one). If the video description or transcript indicates chapters or timestamped sections, try to create one concise bullet point summarizing each major section. Avoid making the list excessively long.",
        takeaway: "Provide a main takeaway. The length and detail should be proportional to the video's length. For longer, more complex videos, this can be 2-4 sentences. For shorter videos, 1-2 sentences is sufficient."
      };
    } else {
      // Use the original, fixed-length instructions for Short, Medium, and Long
      const lengthMap = {
        short: "a short, concise summary (approximately 2-3 sentences).",
        medium: "a standard paragraph (around 150 words).",
        long: "a detailed, multi-paragraph summary (around 300 words).",
      };
      const lengthRequest = lengthMap[summaryMode] || lengthMap.medium;

      promptInstructions = {
        keyPoints: `List the 3-5 most important points or arguments as bullet points. The total summary should be ${lengthRequest}`,
        takeaway: "Concisely state the single most important conclusion or piece of information a viewer should remember."
      };
    }

    return `You are an expert at summarizing YouTube videos. Your task is to analyze the following video details and generate a summary in **${settings.summaryLanguage}**.

**Video Details:**
- Title: ${videoData.title}
- Channel: ${videoData.channel}
- Duration: ${videoData.duration}

**Content to Analyze:**
- **Description:** ${videoData.description}
- **Transcript:** ${videoData.transcript || 'No transcript available.'}

**Output Format:**
Please provide a structured summary with the following sections. Use emojis and markdown for clear formatting.

🎯 **Main Topic**
(Provide a 1-2 sentence overview of the video's main subject.)

📋 **Key Points**
(${promptInstructions.keyPoints})

💡 **Main Takeaway**
(${promptInstructions.takeaway})`;
  }


  // Creates the initial UI shell before the summary is generated
  // displaySummaryShell(videoData) {
  //     const content = this.summaryPanel.querySelector('.summary-content');
  //     content.innerHTML = `
  //         <div class="summary-content-inner">
  //             <div class="summary-result">
  // <div class="video-info">
  //     <h4>${videoData.title}</h4>
  //     <div class="video-meta">
  //         <span class="channel">${videoData.channel}</span>
  //         <span class="duration">${videoData.duration}</span>
  //         <span class="views">${videoData.views}</span>
  //     </div>
  // </div>
  //                 <div class="summary-scrollable">
  //                     <div class="summary-text"></div>
  //                 </div>
  //                 <div class="summary-metadata">
  //                     <small>Generated: ${new Date().toLocaleString()}</small>
  //                     <small>Powered by Google Gemini AI</small>
  //                 </div>
  //             </div>
  //         </div>
  //     `;
  //     return content.querySelector('.summary-text');
  // }

  displaySummaryShell(videoData) {
    const content = this.summaryPanel.querySelector('.summary-content');
    content.innerHTML = `
          <div class="video-info">
              <h4>${videoData.title}</h4>
          </div>
          <div class="summary-scrollable summary-text"></div>
          <div class="summary-metadata">
              <small>Generated: ${new Date().toLocaleString()}</small>
              <small>Powered by OpenRouter AI</small>
          </div>
      `;
    return content.querySelector('.summary-text');
  }

  // Finalizes the UI after the summary has finished streaming
  finalizeSummaryUI(summary, videoData) {
    const footer = this.summaryPanel.querySelector('.summary-footer');
    footer.style.display = 'flex';

    this.setupScrollIndicators();
    this.addFooterEventListeners(summary, videoData);
  }

  setupScrollIndicators() {
    const content = this.summaryPanel.querySelector('.summary-content');
    const scrollableArea = this.summaryPanel.querySelector('.summary-scrollable');

    if (!content || !scrollableArea) return;

    // Add scroll indicator element
    const scrollIndicator = document.createElement('div');
    scrollIndicator.className = 'scroll-indicator';
    scrollIndicator.textContent = '↓ Scroll for more';
    content.appendChild(scrollIndicator);

    // Function to update scroll indicators
    const updateScrollIndicators = () => {
      const { scrollTop, scrollHeight, clientHeight } = scrollableArea;
      const isScrolled = scrollTop > 10;
      const hasMore = scrollTop < scrollHeight - clientHeight - 10;

      content.classList.toggle('scrolled', isScrolled);
      content.classList.toggle('has-more', hasMore);

      if (hasMore) {
        scrollIndicator.textContent = '↓ Scroll for more';
      } else if (isScrolled) {
        scrollIndicator.textContent = '↑ Scroll to top';
      }
    };

    // Initial check
    setTimeout(updateScrollIndicators, 100);

    // Add scroll listener
    scrollableArea.addEventListener('scroll', updateScrollIndicators);

    // Auto-hide scroll indicator after 3 seconds
    setTimeout(() => {
      scrollIndicator.style.opacity = '0';
    }, 3000);

    // Show scroll indicator on hover
    content.addEventListener('mouseenter', () => {
      if (content.classList.contains('has-more')) {
        scrollIndicator.style.opacity = '1';
      }
    });

    content.addEventListener('mouseleave', () => {
      setTimeout(() => {
        scrollIndicator.style.opacity = '0';
      }, 1000);
    });
  }

  formatSummary(summary) {
    return summary
      .replace(/\*\*(.*?)\*\*/g, '<strong>$1</strong>')
      .replace(/\*(.*?)\*/g, '<em>$1</em>')
      .replace(/•/g, '•')
      .replace(/\n\n/g, '</p><p>')
      .replace(/\n/g, '<br>')
      .replace(/^/, '<p>')
      .replace(/$/, '</p>');
  }

  addFooterEventListeners(summary, videoData) {
    const copyBtn = this.summaryPanel.querySelector('.copy-btn');
    const regenerateBtn = this.summaryPanel.querySelector('.regenerate-btn');
    const shareBtn = this.summaryPanel.querySelector('.share-btn');

    copyBtn.onclick = () => this.copyToClipboard(summary);
    regenerateBtn.onclick = () => this.regenerateSummary();
    shareBtn.onclick = () => this.shareSummary(summary, videoData);
  }

  async copyToClipboard(summary) {
    try {
      await navigator.clipboard.writeText(summary);
      this.showToast('Summary copied to clipboard!', 'success');
    } catch (error) {
      console.error('Failed to copy:', error);
      this.showToast('Failed to copy summary', 'error');
    }
  }

  async regenerateSummary() {
    const content = this.summaryPanel.querySelector('.summary-content');
    const footer = this.summaryPanel.querySelector('.summary-footer');

    content.innerHTML = `
      <div class="summary-content-inner">
        <div class="loading-container">
          <div class="loading-spinner"></div>
          <p class="loading-text">Regenerating summary with fresh AI analysis...</p>
        </div>
      </div>
    `;
    footer.style.display = 'none';

    await this.generateSummary();
  }

  shareSummary(summary, videoData) {
    const shareText = `📺 YouTube Video Summary\n\n${videoData.title}\n${videoData.url}\n\n${summary}\n\n🤖 Generated by YouTube Summary AI`;

    if (navigator.share) {
      navigator.share({
        title: 'YouTube Video Summary',
        text: shareText,
        url: videoData.url
      });
    } else {
      // Fallback: copy to clipboard
      this.copyToClipboard(shareText);
      this.showToast('Summary prepared for sharing and copied to clipboard!', 'success');
    }
  }

  displayError(errorMessage) {
    const content = this.summaryPanel.querySelector('.summary-content');
    content.innerHTML = `
      <div class="summary-content-inner">
        <div class="error-container">
          <div class="error-icon">⚠️</div>
          <h4>Error Generating Summary</h4>
          <p class="error-message">${errorMessage}</p>
          <div class="error-actions">
            <button class="retry-btn" onclick="this.closest('.summary-ai-panel').querySelector('.regenerate-btn').click()">
              Try Again
            </button>
            <button class="settings-btn" onclick="chrome.runtime.sendMessage({action: 'openPopup'})">
              Settings
            </button>
          </div>
        </div>
      </div>
    `;
  }

  showToast(message, type = 'info') {
    const toast = document.createElement('div');
    toast.className = `summary-ai-toast toast-${type}`;
    toast.style.cssText = `
      position: fixed;
      top: 20px;
      right: 20px;
      background: ${type === 'success' ? '#4CAF50' : type === 'error' ? '#f44336' : '#2196F3'};
      color: white;
      padding: 16px 24px;
      border-radius: 8px;
      box-shadow: 0 4px 12px rgba(0,0,0,0.3);
      z-index: 100000;
      font-family: Roboto, Arial, sans-serif;
      font-size: 14px;
      font-weight: 500;
      opacity: 0;
      transform: translateX(100%);
      transition: all 0.3s ease;
    `;
    toast.textContent = message;

    document.body.appendChild(toast);

    // Trigger animation
    setTimeout(() => {
      toast.style.opacity = '1';
      toast.style.transform = 'translateX(0)';
    }, 100);

    // Remove after 3 seconds
    setTimeout(() => {
      toast.style.opacity = '0';
      toast.style.transform = 'translateX(100%)';
      setTimeout(() => toast.remove(), 300);
    }, 3000);
  }

  async updateUsageStats(timeSaved) {
    try {
      await chrome.runtime.sendMessage({
        action: 'updateUsageStats',
        timeSaved: timeSaved
      });
    } catch (error) {
      console.log('Could not update usage stats:', error);
      // Non-critical error, continue silently
    }
  }

  setupNavigationListener() {
    // Listen for YouTube navigation changes
    let currentUrl = window.location.href;

    // Listen for messages from background script
    chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
      if (message.action === 'triggerSummary') {
        this.toggleSummaryPanel();
        sendResponse({ success: true });
      } else if (message.action === 'youtubeNavigation') {
        // Handle YouTube SPA navigation
        this.handleNavigation(message.url);
        sendResponse({ success: true });
      }
    });

    const observer = new MutationObserver(() => {
      if (window.location.href !== currentUrl) {
        currentUrl = window.location.href;
        this.handleNavigation(currentUrl);
      }
    });

    observer.observe(document.body, {
      childList: true,
      subtree: true
    });
  }

  handleNavigation(newUrl) {
    // Clean up existing elements
    if (this.summaryButton) {
      this.summaryButton.remove();
      this.summaryButton = null;
    }
    if (this.summaryPanel) {
      this.summaryPanel.remove();
      this.summaryPanel = null;
    }

    // Clear any pending button search
    if (this.buttonSearchTimeout) {
      clearTimeout(this.buttonSearchTimeout);
      this.buttonSearchTimeout = null;
    }

    // Re-initialize if on video page
    if (this.isVideoPage()) {
      this.currentVideoId = this.getVideoId();
      if (this.currentVideoId) {
        this.buttonSearchTimeout = setTimeout(() => {
          this.addSummaryButton();
          // FIX: Also check for auto-summarize on navigation
          this.handleAutoSummarize();
        }, 2000);
      }
    }
  }
}

// Enhanced CSS styles
const style = document.createElement('style');
style.textContent = `
  .summary-ai-panel {
    background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
    border-radius: 16px;
    padding: 0;
    margin: 16px 0;
    box-shadow: 0 8px 32px rgba(102, 126, 234, 0.3);
    font-family: 'Roboto', Arial, sans-serif;
    color: white;
    overflow: hidden;
    animation: slideInUp 0.5s ease-out;
    position: relative;
    z-index: 1000;
  }

  @keyframes slideInUp {
    from {
      opacity: 0;
      transform: translateY(30px);
    }
    to {
      opacity: 1;
      transform: translateY(0);
    }
  }

  .summary-header {
    background: rgba(255, 255, 255, 0.1);
    padding: 20px 24px;
    display: flex;
    justify-content: space-between;
    align-items: center;
    border-bottom: 1px solid rgba(255, 255, 255, 0.2);
    backdrop-filter: blur(10px);
  }

  .summary-title {
    display: flex;
    align-items: center;
    gap: 12px;
  }

  .summary-title h3 {
    margin: 0;
    font-size: 20px;
    font-weight: 600;
    background: linear-gradient(45deg, #fff, #e3f2fd);
    -webkit-background-clip: text;
    -webkit-text-fill-color: transparent;
    background-clip: text;
  }

  .summary-title svg {
    opacity: 0.9;
  }

  .close-btn {
    background: rgba(255, 255, 255, 0.2);
    border: none;
    color: white;
    width: 32px;
    height: 32px;
    border-radius: 50%;
    cursor: pointer;
    font-size: 20px;
    display: flex;
    align-items: center;
    justify-content: center;
    transition: all 0.3s ease;
    backdrop-filter: blur(10px);
  }

  .close-btn:hover {
    background: rgba(255, 255, 255, 0.3);
    transform: scale(1.1);
  }

  .summary-content {
    padding: 0;
    min-height: 200px;
    max-height: 500px;
    overflow-y: auto;
    position: relative;
  }

  .summary-content-inner {
    padding: 24px;
  }

  .loading-container {
    text-align: center;
    padding: 40px 20px;
  }

  .loading-spinner {
    width: 40px;
    height: 40px;
    border: 3px solid rgba(255, 255, 255, 0.3);
    border-top: 3px solid white;
    border-radius: 50%;
    margin: 0 auto 20px;
    animation: spin 1s linear infinite;
  }

  @keyframes spin {
    0% { transform: rotate(0deg); }
    100% { transform: rotate(360deg); }
  }

  .loading-text {
    font-size: 16px;
    margin: 0 0 24px 0;
    opacity: 0.9;
  }

  .loading-steps {
    display: flex;
    flex-direction: column;
    gap: 8px;
    max-width: 300px;
    margin: 0 auto;
  }

  .step {
    padding: 8px 16px;
    background: rgba(255, 255, 255, 0.1);
    border-radius: 20px;
    font-size: 14px;
    opacity: 0.5;
    transition: all 0.3s ease;
    backdrop-filter: blur(10px);
  }

  .step.active {
    opacity: 1;
    background: rgba(255, 255, 255, 0.2);
    transform: scale(1.02);
  }

  .summary-result {
    height: 100%;
    display: flex;
    flex-direction: column;
  }

  .summary-scrollable {
    flex: 1;
    overflow-y: auto;
    padding: 16px 0;
    margin: 0 -4px;
    padding-right: 8px;
  }

  /* Scroll indicator shadows */
  .summary-content::before {
    content: '';
    position: absolute;
    top: 0;
    left: 0;
    right: 0;
    height: 20px;
    background: linear-gradient(to bottom, rgba(102, 126, 234, 0.1), transparent);
    pointer-events: none;
    z-index: 1;
    opacity: 0;
    transition: opacity 0.3s ease;
  }

  .summary-content.scrolled::before {
    opacity: 1;
  }

  .summary-content::after {
    content: '';
    position: absolute;
    bottom: 0;
    left: 0;
    right: 0;
    height: 20px;
    background: linear-gradient(to top, rgba(102, 126, 234, 0.1), transparent);
    pointer-events: none;
    z-index: 1;
    opacity: 0;
    transition: opacity 0.3s ease;
  }

  .summary-content.has-more::after {
    opacity: 1;
  }

  /* Scroll indicator text */
  .scroll-indicator {
    position: absolute;
    bottom: 8px;
    right: 16px;
    background: rgba(255, 255, 255, 0.9);
    color: #667eea;
    padding: 4px 8px;
    border-radius: 12px;
    font-size: 11px;
    font-weight: 600;
    opacity: 0;
    transform: translateY(10px);
    transition: all 0.3s ease;
    pointer-events: none;
    z-index: 2;
  }

  .summary-content.has-more .scroll-indicator {
    opacity: 1;
    transform: translateY(0);
  }
  .summary-scrollable::-webkit-scrollbar {
    width: 8px;
  }

  .summary-scrollable::-webkit-scrollbar-track {
    background: rgba(255, 255, 255, 0.1);
    border-radius: 4px;
  }

  .summary-scrollable::-webkit-scrollbar-thumb {
    background: rgba(255, 255, 255, 0.3);
    border-radius: 4px;
  }

  .summary-scrollable::-webkit-scrollbar-thumb:hover {
    background: rgba(255, 255, 255, 0.5);
  }

  /* Firefox scrollbar styling */
  .summary-scrollable {
    scrollbar-width: thin;
    scrollbar-color: rgba(255, 255, 255, 0.3) rgba(255, 255, 255, 0.1);
  }
    background: rgba(255, 255, 255, 0.1);
    padding: 16px;
    border-radius: 12px;
    margin-bottom: 20px;
    backdrop-filter: blur(10px);
  }

  .video-info h4 {
    margin: 0 0 8px 0;
    font-size: 16px;
    font-weight: 600;
    line-height: 1.4;
  }

  .video-meta {
    display: flex;
    gap: 16px;
    font-size: 13px;
    opacity: 0.8;
    flex-wrap: wrap;
  }

  .video-meta span {
    background: rgba(255, 255, 255, 0.15);
    padding: 4px 8px;
    border-radius: 4px;
  }

  .summary-text {
    line-height: 1.6;
    font-size: 14px;
    flex: 1;
  }

  .summary-text p {
    margin: 0 0 16px 0;
  }

  .summary-text strong {
    font-weight: 600;
    color: #e3f2fd;
  }

  .summary-text em {
    font-style: italic;
    opacity: 0.9;
  }

  .summary-metadata {
    margin-top: 16px;
    padding-top: 16px;
    border-top: 1px solid rgba(255, 255, 255, 0.2);
    display: flex;
    justify-content: space-between;
    font-size: 12px;
    opacity: 0.7;
    flex-shrink: 0;
  }

  .summary-footer {
    background: rgba(255, 255, 255, 0.1);
    padding: 16px 24px;
    display: flex;
    gap: 12px;
    justify-content: center;
    border-top: 1px solid rgba(255, 255, 255, 0.2);
    backdrop-filter: blur(10px);
  }

  .action-btn {
    background: rgba(255, 255, 255, 0.2);
    border: none;
    color: white;
    padding: 10px 16px;
    border-radius: 8px;
    cursor: pointer;
    font-size: 14px;
    font-weight: 500;
    display: flex;
    align-items: center;
    gap: 8px;
    transition: all 0.3s ease;
    backdrop-filter: blur(10px);
  }

  .action-btn:hover {
    background: rgba(255, 255, 255, 0.3);
    transform: translateY(-2px);
  }

  .error-container {
    text-align: center;
    padding: 40px 20px;
  }

  .error-icon {
    font-size: 48px;
    margin-bottom: 16px;
  }

  .error-container h4 {
    margin: 0 0 12px 0;
    font-size: 18px;
    color: #ffcdd2;
  }

  .error-message {
    margin: 0 0 20px 0;
    opacity: 0.9;
    line-height: 1.5;
  }

  .error-actions {
    display: flex;
    gap: 12px;
    justify-content: center;
  }

  .retry-btn, .settings-btn {
    background: rgba(255, 255, 255, 0.2);
    border: none;
    color: white;
    padding: 10px 20px;
    border-radius: 8px;
    cursor: pointer;
    font-size: 14px;
    font-weight: 500;
    transition: all 0.3s ease;
    backdrop-filter: blur(10px);
  }

  .retry-btn:hover, .settings-btn:hover {
    background: rgba(255, 255, 255, 0.3);
  }

  /* Mobile responsiveness */
  @media (max-width: 768px) {
    .summary-ai-panel {
      margin: 8px;
      border-radius: 12px;
    }

    .summary-header {
      padding: 16px;
    }

    .summary-title h3 {
      font-size: 18px;
    }

    .summary-content {
      padding: 16px;
    }

    .summary-footer {
      padding: 12px 16px;
      flex-wrap: wrap;
    }

    .action-btn {
      padding: 8px 12px;
      font-size: 13px;
    }

    .video-meta {
      flex-direction: column;
      gap: 8px;
    }
  }

  /* Dark theme compatibility */
  @media (prefers-color-scheme: dark) {
    .summary-ai-panel {
      box-shadow: 0 8px 32px rgba(0, 0, 0, 0.4);
    }
  }
`;
document.head.appendChild(style);

// Initialize the extension
console.log('🚀 YouTube Summary AI content script loading...');
new YouTubeSummaryAI();