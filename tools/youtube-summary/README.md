# YouTube Summary AI

A powerful browser extension that provides AI-powered summaries of YouTube videos using Google Gemini AI. Save time and understand key points quickly without watching entire videos.

## 🚀 Features

- **AI-Powered Summaries**: Get intelligent summaries of YouTube videos using Google Gemini AI
- **Quick Access**: Right-click on any YouTube video to get instant summaries
- **Customizable Options**: Configure your API key and summary preferences
- **Clean Interface**: Modern, user-friendly popup interface
- **Context Menu Integration**: Easy access from browser context menu
- **Download Summaries**: Save summaries as text files for offline reading
- **Multi-Browser Support**: Available for Chrome and Firefox

## 📋 Requirements

- Google Chrome or Mozilla Firefox browser
- Google Gemini AI API key (free tier available)

## 🛠️ Installation

### From Source

1. Clone this repository:
   ```bash
   git clone https://github.com/yourusername/youtube-summery.git
   cd youtube-summery
   ```

2. Open your browser's extension page:
   - **Chrome**: Go to `chrome://extensions/`
   - **Firefox**: Go to `about:debugging#/runtime/this-firefox`

3. Enable "Developer mode" (Chrome) or "Load Temporary Add-on" (Firefox)

4. Load the extension:
   - **Chrome**: Click "Load unpacked" and select the `chrome` folder
   - **Firefox**: Click "Load Temporary Add-on" and select the `manifest.json` file inside the `firefox` folder

5. The extension should now appear in your extensions list

## ⚙️ Configuration

1. Click on the extension icon in your browser toolbar
2. Click on the settings/options icon
3. Enter your Google Gemini AI API key
4. Configure your preferred summary settings
5. Save your settings

### Getting a Google Gemini AI API Key

1. Visit [Google AI Studio](https://makersuite.google.com/app/apikey)
2. Sign in with your Google account
3. Create a new API key
4. Copy the key and paste it in the extension options

## 🎯 Usage

1. Navigate to any YouTube video
2. Right-click on the video page
3. Select "Get AI Summary" from the context menu
4. Wait for the AI to generate a summary
5. View the summary in the popup window
6. Optionally download the summary as a text file

## 📁 Project Structure

```
youtube-summery/
├── README.md              # Project documentation
├── chrome/                # Chrome extension source files
│   ├── manifest.json
│   ├── background.js
│   ├── content.js
│   ├── popup.html
│   ├── popup.js
│   ├── options.html
│   ├── options.js
│   ├── styles.css
│   └── icons/
│       ├── icon16.png
│       ├── icon32.png
│       ├── icon48.png
│       └── icon128.png
└── firefox/               # Firefox extension source files
    ├── manifest.json
    ├── background.js
    ├── content.js
    ├── popup.html
    ├── popup.js
    ├── options.html
    ├── options.js
    ├── styles.css
    └── icons/
        ├── icon16.png
        ├── icon32.png
        ├── icon48.png
        └── icon128.png
```

## 🔧 Technical Details

- **Manifest Version**: 3 (Latest Chrome/Firefox extension standard)
- **Permissions**: 
  - `storage` - For saving user preferences
  - `activeTab` - For accessing current YouTube page
  - `scripting` - For injecting content scripts
  - `contextMenus` - For right-click menu integration
  - `downloads` - For downloading summaries
  - `webNavigation` - For page navigation events

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'Add some amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

## 📝 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## ⚠️ Disclaimer

This extension uses Google Gemini AI API. Please ensure you comply with Google's terms of service and API usage limits. The extension is provided as-is without any warranties.

## 🐛 Issues

If you encounter any issues or have feature requests, please [open an issue](https://github.com/yourusername/youtube-summery/issues) on GitHub.

## 📞 Support

For support, please contact [your-email@example.com] or create an issue on GitHub.

---

**Made with ❤️ for the YouTube community**