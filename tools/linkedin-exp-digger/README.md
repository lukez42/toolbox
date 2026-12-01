# LinkedIn Experience Digger

A Python tool that automates the extraction of latest employment information from LinkedIn profiles using UI automation and local LLMs (Ollama).

## Project Structure

```
linkedin-exp-digger/
├── linkedin_scraper_llm.py    # Main Python script
└── README.md
```

## Features

- Reads LinkedIn profile URLs from a CSV file
- Uses UI automation to visit profiles and extract job information
- Leverages local LLMs (Ollama) for intelligent job information extraction and try to produce deterministic outcome.
- Multiple model options with different capabilities:
  - Llama 3.2 1B (Fast & Efficient)
  - Gemma 3 1B (Reliable)
  - Qwen 3 1.7B (Reasoning)
  - DeepSeek R1 1.5B (Advanced Reasoning)
- Human-like browsing patterns to avoid detection
- Automatic scrolling and reading simulation
- Incremental saving to prevent data loss
- Comprehensive logging system
- macOS-specific optimizations using AppleScript

## Requirements

- Python 3.8+
- macOS (for AppleScript automation)
- Google Chrome
- Ollama installed and running locally
- Required Python packages:
  - pandas
  - pyautogui
  - pyperclip
  - requests
  - ollama

## Installation

1. Clone this repository
   ```bash
   git clone https://github.com/lukez42/linkedin-exp-digger.git
   cd linkedin-exp-digger
   ```

2. Install Python dependencies
   ```bash
   pip install pandas pyautogui pyperclip requests ollama
   ```

3. Install Ollama
   ```bash
   # Follow instructions at https://ollama.ai/download
   # Then pull the required models:
   ollama pull llama3.2:1b-instruct-q5_1
   ollama pull gemma3:1b-it-q8_0
   ollama pull qwen3:1.7b-q8_0
   ollama pull deepseek-r1:1.5b-qwen-distill-q8_0
   ```

## Setup

1. Prepare your input CSV file:
   - Create a CSV file named `Collections_New_Updated_LinkedIn.csv` in the project directory
   - Ensure it has a column named "LinkedIn" containing LinkedIn profile URLs
   - Example format:
     ```
     Name,Email,LinkedIn
     John Doe,john@example.com,https://www.linkedin.com/in/johndoe/
     Jane Smith,jane@example.com,https://www.linkedin.com/in/janesmith/
     ```

2. Configuration:
   - The script uses several configurable parameters in `linkedin_scraper_llm.py`:
   - `CSV_FILE_PATH`: Path to your input CSV file
   - `LINKEDIN_URL_COLUMN`: Column name containing LinkedIn URLs
   - Timing configurations for human-like behavior
   - Model configurations for different LLM options

## Usage

1. Start Ollama server:
   ```bash
   ollama serve
   ```

2. Run the script:
   ```bash
   python linkedin_scraper_llm.py
   ```

3. Initial Setup:
   - The script will check for necessary permissions
   - You'll be prompted to select an LLM model
   - Make sure you're logged into LinkedIn in Chrome
   - Keep Chrome visible and don't minimize it

4. Processing Profiles:
   - The script will process each profile in your CSV
   - Data is saved after each profile
   - Progress is logged to `linkedin_ui_automation.log`
   - The script takes natural breaks between profiles
   - Move mouse to top-left corner to stop (failsafe)

## Output Format

The script updates your CSV with these additional columns:
- Role: Latest job title
- Company: Latest company name
- Start Date: Job start date (MMM YYYY format)
- End Date: Job end date or "Present"
- Employment Type: Full-time, Part-time, Contract, etc.
- Currently Employed: "Yes" or "No"

## Model Selection

The script offers four different LLM models:

1. **Llama 3.2 1B** (Fast & Efficient)
   - Best for quick processing
   - Uses Generate API
   - Good for straightforward extractions

2. **Gemma 3 1B** (Reliable)
   - Balanced performance
   - Uses Generate API
   - Good for standard profiles

3. **Qwen 3 1.7B** (Reasoning)
   - Enhanced reasoning capabilities
   - Uses Chat API
   - Better for complex job descriptions

4. **DeepSeek R1 1.5B** (Advanced Reasoning)
   - Most advanced reasoning
   - Uses Chat API
   - Best for complex or unusual job formats

## Troubleshooting

- **Permission Issues**: 
  - Grant accessibility permissions to Terminal/Python
  - System Preferences > Security & Privacy > Privacy > Accessibility

- **Ollama Issues**:
  - Ensure Ollama is running (`ollama serve`)
  - Verify model installation (`ollama list`)
  - Check Ollama connection (http://localhost:11434)

- **Browser Issues**:
  - Keep Chrome visible and logged into LinkedIn
  - Don't minimize the browser window
  - Complete any security challenges manually

- **Extraction Issues**:
  - Check the log file for detailed error messages
  - Try a different LLM model
  - Verify the profile is publicly accessible

## Safety Features

- Failsafe: Move mouse to top-left corner to stop
- Automatic saving after each profile
- Human-like delays and behavior
- Permission checks before starting
- Error handling and logging

## License

This project is for private use only.

## Author

Luke Z

## Disclaimer

This tool is for educational and research purposes only. Use responsibly and in accordance with LinkedIn's terms of service. The tool includes human-like delays and behavior to respect LinkedIn's servers and avoid detection.