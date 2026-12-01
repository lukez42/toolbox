import pandas as pd
import pyautogui
import time
import random
import json
import requests
import subprocess
import os
import logging
from datetime import datetime
import pyperclip
import argparse
import sys
import re

# --- Configuration ---
CSV_FILE_PATH = "Collections_New_Updated_LinkedIn.csv"
LINKEDIN_URL_COLUMN = "LinkedIn"

# --- Available Models ---
AVAILABLE_MODELS = {
    "1": {
        "name": "llama3.2:1b-instruct-q5_1",
        "display_name": "Llama 3.2 1B (Fast & Efficient)",
        "use_chat_api": False,
        "options": {
            "temperature": 0.01,
            "top_p": 0.9,
            "seed": 42,
            "repeat_penalty": 1.0,
            "stop": ["\n\n", "### "],
            "num_predict": 512
        }
    },
    "2": {
        "name": "gemma3:1b-it-q8_0",
        "display_name": "Gemma 3 1B (Reliable)",
        "use_chat_api": False,
        "options": {
            "temperature": 0.01,
            "top_p": 0.9,
            "seed": 42,
            "repeat_penalty": 1.0,
            "stop": ["\n\n", "```"],
            "num_predict": 512
        }
    },
    "3": {
        "name": "qwen3:1.7b-q8_0",
        "display_name": "Qwen 3 1.7B (Reasoning)",
        "use_chat_api": True,
        "options": {
            "temperature": 0.01,
            "top_p": 0.9,
            "seed": 42,
            "repeat_penalty": 1.0,
            "num_predict": 512
        }
    },
    "4": {
        "name": "deepseek-r1:1.5b-qwen-distill-q8_0",
        "display_name": "DeepSeek R1 1.5B (Advanced Reasoning)",
        "use_chat_api": True,
        "options": {
            "temperature": 0.01,
            "top_p": 0.9,
            "seed": 42,
            "repeat_penalty": 1.0,
            "num_predict": 512
        }
    }
}

# --- Timing Configuration (Human-like delays) ---
MIN_PAGE_LOAD_DELAY = 3
MAX_PAGE_LOAD_DELAY = 6
MIN_ACTION_DELAY = 0.5
MAX_ACTION_DELAY = 1.5
MIN_READING_DELAY = 2
MAX_READING_DELAY = 5

# --- Safety Settings ---
pyautogui.FAILSAFE = True  # Move mouse to top-left corner to stop
pyautogui.PAUSE = 0.5  # Small pause between actions

# --- Logging Setup ---
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(levelname)s - %(message)s',
    handlers=[
        logging.FileHandler('linkedin_ui_automation.log'),
        logging.StreamHandler()
    ]
)

def select_model():
    """Interactive model selection."""
    print("\n" + "="*60)
    print("🤖 Choose your LLM Model for Job Extraction")
    print("="*60)
    
    for key, model_info in AVAILABLE_MODELS.items():
        api_type = "Chat API" if model_info["use_chat_api"] else "Generate API"
        print(f"{key}. {model_info['display_name']}")
        print(f"   Model: {model_info['name']}")
        print(f"   API: {api_type}")
        print()
    
    while True:
        choice = input("Select model (1-4) or 'q' to quit: ").strip()
        if choice.lower() == 'q':
            print("Goodbye!")
            sys.exit(0)
        elif choice in AVAILABLE_MODELS:
            selected_model = AVAILABLE_MODELS[choice]
            print(f"\n✅ Selected: {selected_model['display_name']}")
            print(f"Model: {selected_model['name']}")
            print(f"API: {'Chat' if selected_model['use_chat_api'] else 'Generate'}")
            return selected_model
        else:
            print("❌ Invalid choice. Please select 1-4 or 'q' to quit.")

def test_ollama_connection(model_name):
    """Test if Ollama is running and the specific model is available."""
    try:
        response = requests.get("http://localhost:11434/api/tags", timeout=5)
        if response.status_code != 200:
            logging.error("Ollama is not running. Please start Ollama first.")
            return False
        
        models = response.json().get('models', [])
        available_models = [model['name'] for model in models]
        
        if model_name not in available_models:
            logging.error(f"Model '{model_name}' not found. Available models: {available_models}")
            logging.info(f"Please install the model with: ollama pull {model_name}")
            return False
        
        logging.info(f"✅ Ollama is running with model '{model_name}'")
        return True
        
    except requests.RequestException as e:
        logging.error(f"Failed to connect to Ollama: {e}")
        return False

def construct_prompt_for_generate(raw_text):
    """Constructs prompts for models using the generate API."""
    system_prompt = """You are a JSON extraction assistant. Extract ONLY the LATEST job information and output ONLY a valid JSON object.

Rules:
1. Output ONLY the JSON object - no markdown, no explanations, no thinking
2. Start with { and end with }
3. Use these exact keys: "Role", "Company", "Start", "End", "Type", "Currently employed"
4. Date format: "MMM YYYY" (e.g., "Oct 2024", "May 2022")
5. If job is current, End = "Present" and Currently employed = "Yes"
6. If job has ended, Currently employed = "No"
7. Type must be one of: Full-time, Part-time, Contract, Freelance, Internship, Volunteer, Other, NA
8. If information is missing, use "NA"
9. For freelance positions without a company name, set Company = "NA"
10. Extract the LATEST job listed in the text
11. DO NOT use example values - extract ACTUAL values from the text

Example input: "Software Engineer at Google · Full-time Oct 2023 - Present"
Example output: {"Role": "Software Engineer", "Company": "Google", "Start": "Oct 2023", "End": "Present", "Type": "Full-time", "Currently employed": "Yes"}"""

    user_prompt = f"""
Extract job details from this text:
{raw_text}

Output JSON:"""
    
    return system_prompt + "\n\n" + user_prompt

def construct_chat_messages(raw_text):
    """Constructs chat messages for models using the chat API."""
    system_message = {
        "role": "system", 
        "content": "You are a JSON extraction bot. Extract ONLY the LATEST job information and output ONLY valid JSON with no thinking tags, no explanations, no markdown."
    }
    
    user_message = {
        "role": "user",
        "content": f"""Extract job details from: "{raw_text}"

Output this exact JSON format (replace values with extracted data):
{{"Role": "[job title]", "Company": "[company or NA]", "Start": "[MMM YYYY]", "End": "[Present or MMM YYYY]", "Type": "[Full-time/Part-time/Self-employed/Contract/Freelance/Internship/Apprenticeship/Temporary/NA]", "Currently employed": "[Yes if End=Present, else No]"}}

JSON:"""
    }
    
    return [system_message, user_message]

def clean_json_response(raw_response):
    """Cleans the model output to extract valid JSON."""
    # Remove markdown code blocks
    raw_response = re.sub(r'```json\s*', '', raw_response)
    raw_response = re.sub(r'```\s*', '', raw_response)
    
    # For models that output thinking tags, try to find JSON within or after the thinking
    if '<think>' in raw_response:
        # Look for JSON pattern after thinking tags
        json_pattern = r'\{[^{}]*"Role"[^{}]*"Company"[^{}]*\}'
        matches = re.findall(json_pattern, raw_response, re.DOTALL)
        if matches:
            # Return the last/best match
            return matches[-1]
    
    # Remove thinking tags completely
    raw_response = re.sub(r'<think>.*?</think>', '', raw_response, flags=re.DOTALL)
    raw_response = re.sub(r'<think>.*', '', raw_response, flags=re.DOTALL)
    
    # Try to find a complete JSON object
    brace_count = 0
    start_idx = -1
    
    for i, char in enumerate(raw_response):
        if char == '{':
            if start_idx == -1:
                start_idx = i
            brace_count += 1
        elif char == '}':
            brace_count -= 1
            if brace_count == 0 and start_idx != -1:
                return raw_response[start_idx:i+1]
    
    # If JSON is incomplete (missing closing brace), try to fix it
    if start_idx != -1 and brace_count > 0:
        json_str = raw_response[start_idx:]
        missing_braces = '}' * brace_count
        return json_str + missing_braces
    
    return raw_response.strip()

def extract_with_ollama(page_text, model_config):
    """Extract employment information using selected Ollama model."""
    
    try:
        import ollama
    except ImportError:
        logging.error("Ollama library not installed. Install with: pip install ollama")
        return None
    
    print(f"\n🔍 DEBUG: Analyzing {len(page_text)} characters with {model_config['display_name']}...")
    
    # Step 1: Look for Experience section
    experience_markers = ["ExperienceExperience", "Experience\nExperience", "Experience Experience"]
    experience_text = ""
    found_experience = False
    
    for marker in experience_markers:
        if marker in page_text:
            print(f"✅ Found Experience section marker: '{marker}'")
            exp_start = page_text.find(marker)
            # Get 1000 characters after the marker for context
            experience_text = page_text[exp_start:exp_start + 200]
            found_experience = True
            break
    
    if not found_experience:
        print("❌ No Experience section found in page text. Skipping extraction.")
        return {
            "Role": "N/A - No Experience Section",
            "Company": "N/A",
            "Start": "N/A",
            "End": "N/A",
            "Type": "N/A",
            "Currently employed": "N/A"
        }
    
    # Step 2: Filter and clean the experience text
    print(f"\n📝 Experience text (first 100 chars):")
    print("=" * 60)
    print(experience_text[:100])
    print("=" * 60)
    
    print(f"\n🤖 Sending to {model_config['display_name']}...")
    
    try:
        # Use different API based on model configuration
        if model_config["use_chat_api"]:
            # Use chat API for reasoning models
            messages = construct_chat_messages(experience_text)
            response = ollama.chat(
                model=model_config["name"],
                messages=messages,
                options=model_config["options"]
            )
            raw_response_text = response['message']['content'].strip()
        else:
            # Use generate API for traditional models
            full_prompt = construct_prompt_for_generate(experience_text)
            response = ollama.generate(
                model=model_config["name"],
                prompt=full_prompt,
                stream=False,
                options=model_config["options"]
            )
            raw_response_text = response['response'].strip()
        
        print(f"\n📤 {model_config['display_name']} Response:")
        print("=" * 60)
        print(raw_response_text)
        print("=" * 60)
        
        # Clean and parse the response
        cleaned_response = clean_json_response(raw_response_text)
        
        try:
            parsed_json = json.loads(cleaned_response)
            
            # Validate and fix the output
            required_keys = ["Role", "Company", "Start", "End", "Type", "Currently employed"]
            
            # Ensure all keys exist
            for key in required_keys:
                if key not in parsed_json:
                    parsed_json[key] = "NA"
            
            # Fix Currently employed based on End date
            if parsed_json.get("End", "").lower() == "present":
                parsed_json["Currently employed"] = "Yes"
            elif parsed_json.get("End", "NA") != "NA":
                parsed_json["Currently employed"] = "No"
            
            # Validate Type field
            valid_types = ["Full-time", "Part-time", "Contract", "Freelance", 
                          "Internship", "Volunteer", "Other", "NA"]
            if parsed_json.get("Type") not in valid_types:
                # Try to map common variations
                type_mapping = {
                    "full-time": "Full-time",
                    "part-time": "Part-time", 
                    "contract": "Contract",
                    "freelance": "Freelance",
                    "intern": "Internship",
                    "volunteer": "Volunteer"
                }
                type_lower = str(parsed_json.get("Type", "")).lower()
                parsed_json["Type"] = type_mapping.get(type_lower, "Other")
            
            print(f"\n🧩 Parsed Job Data:")
            for key, value in parsed_json.items():
                print(f"  {key}: {value}")
            
            if parsed_json and parsed_json.get('Role') != "N/A" and len(parsed_json.get('Role', '')) > 5:
                logging.info(f"✅ Extracted: {parsed_json.get('Role', 'N/A')} at {parsed_json.get('Company', 'N/A')}")
                return parsed_json
            else:
                logging.warning(f"⚠️ Incomplete extraction: {parsed_json}")
                return parsed_json  # Return even incomplete data for debugging
                
        except json.JSONDecodeError as e:
            print(f"❌ JSON parsing error: {e}")
            print(f"Cleaned response: {cleaned_response}")
            logging.error(f"JSON parsing failed: {e}")
            return None
            
    except Exception as e:
        print(f"❌ {model_config['display_name']} extraction error: {e}")
        logging.error(f"Ollama extraction failed: {e}")
        return None

def open_browser_and_navigate(url):
    """Open browser and navigate to URL using AppleScript."""
    script = f'''
    tell application "Google Chrome"
        activate
        if (count windows) = 0 then
            make new window
        end if
        set URL of active tab of first window to "{url}"
    end tell
    '''
    
    try:
        subprocess.run(['osascript', '-e', script], check=True)
        logging.info(f"🌐 Navigated to: {url}")
        return True
    except subprocess.CalledProcessError as e:
        logging.error(f"Failed to open browser: {e}")
        return False

def wait_for_page_load():
    """Wait for page to load with human-like timing."""
    delay = random.uniform(MIN_PAGE_LOAD_DELAY, MAX_PAGE_LOAD_DELAY)
    logging.info(f"⏳ Waiting {delay:.1f}s for page to load...")
    time.sleep(delay)

def human_like_delay(min_delay=None, max_delay=None):
    """Add human-like delay between actions."""
    min_d = min_delay or MIN_ACTION_DELAY
    max_d = max_delay or MAX_ACTION_DELAY
    delay = random.uniform(min_d, max_d)
    time.sleep(delay)

def simulate_human_reading():
    """Simulate human reading behavior with simple scrolling using AppleScript."""
    logging.info("📖 Simulating human reading behavior...")
    
    try:
        # Use AppleScript for more reliable scrolling
        scroll_script = '''
        tell application "Google Chrome"
            activate
            tell application "System Events"
                repeat 3 times
                    key code 125  -- Down arrow
                    key code 125  -- Down arrow  
                    key code 125  -- Down arrow
                    delay 1.5
                    key code 126  -- Up arrow
                    delay 1
                end repeat
                
                -- Scroll down more to see content
                repeat 5 times
                    key code 125  -- Down arrow
                    delay 0.8
                end repeat
            end tell
        end tell
        '''
        
        subprocess.run(['osascript', '-e', scroll_script], check=True)
        
        # Final reading pause
        reading_delay = random.uniform(MIN_READING_DELAY, MAX_READING_DELAY)
        logging.info(f"📚 Reading content for {reading_delay:.1f}s...")
        time.sleep(reading_delay)
        
    except Exception as e:
        logging.warning(f"⚠️ Scrolling failed, using fallback: {e}")
        # Simple fallback delay
        time.sleep(random.uniform(MIN_READING_DELAY, MAX_READING_DELAY))

def copy_page_content():
    """Copy all page content using AppleScript System Events."""
    logging.info("📋 Copying page content using AppleScript...")
    
    # Clear clipboard first
    pyperclip.copy("")
    time.sleep(0.5)
    
    try:
        # Use AppleScript System Events
        applescript = '''
        tell application "Google Chrome"
            activate
            delay 0.5
            tell application "System Events"
                key code 0 using command down  -- Cmd+A (Select All)
                delay 1
                key code 8 using command down  -- Cmd+C (Copy)
                delay 2
            end tell
        end tell
        '''
        
        logging.info("🔄 Executing AppleScript copy command...")
        subprocess.run(['osascript', '-e', applescript], check=True)
        time.sleep(2)  # Give extra time for copy operation
        
        # Get clipboard content
        clipboard_content = pyperclip.paste()
        
        if clipboard_content and len(clipboard_content.strip()) > 100:
            logging.info(f"✅ Successfully copied {len(clipboard_content)} characters")
            return clipboard_content
        else:
            logging.warning(f"⚠️ Insufficient content copied ({len(clipboard_content) if clipboard_content else 0} chars)")
            
            # One retry with longer delays
            logging.info("🔄 Retrying with longer delays...")
            pyperclip.copy("")
            time.sleep(1)
            
            applescript_retry = '''
            tell application "Google Chrome"
                activate
                delay 1
                tell application "System Events"
                    key code 0 using command down
                    delay 2
                    key code 8 using command down
                    delay 3
                end tell
            end tell
            '''
            
            subprocess.run(['osascript', '-e', applescript_retry], check=True)
            time.sleep(3)
            
            clipboard_content = pyperclip.paste()
            if clipboard_content and len(clipboard_content.strip()) > 100:
                logging.info(f"✅ Retry successful: {len(clipboard_content)} characters")
                return clipboard_content
            else:
                logging.error("❌ Both attempts failed to copy sufficient content")
                return None
                
    except subprocess.CalledProcessError as e:
        logging.error(f"❌ AppleScript execution failed: {e}")
        return None
    except Exception as e:
        logging.error(f"❌ Unexpected error during copy: {e}")
        return None

def ensure_browser_focus():
    """Ensure browser has focus using AppleScript."""
    try:
        # Simple Chrome activation
        applescript = '''
        tell application "Google Chrome"
            activate
            delay 1
        end tell
        '''
        subprocess.run(['osascript', '-e', applescript], check=True)
        
        logging.info("✅ Browser focused using AppleScript")
        return True
        
    except Exception as e:
        logging.error(f"❌ Failed to focus browser: {e}")
        return False

def process_linkedin_profile_ui(url, row_number, model_config):
    """Process a LinkedIn profile using UI automation with selected model."""
    logging.info(f"🔍 Processing profile {row_number}: {url}")
    
    try:
        # Open browser and navigate to URL
        if not open_browser_and_navigate(url):
            return {'Role': 'BROWSER_ERROR'}
        
        # Wait for page to load
        wait_for_page_load()
        
        # Ensure browser has proper focus
        if not ensure_browser_focus():
            return {'Role': 'FOCUS_ERROR'}
        
        # Simulate human reading behavior
        simulate_human_reading()
        
        # Ensure focus again before copying
        ensure_browser_focus()
        
        # Copy page content using AppleScript
        page_content = copy_page_content()
        
        if not page_content or len(page_content.strip()) < 100:
            logging.warning(f"⚠️ Insufficient content copied from {url} (length: {len(page_content) if page_content else 0})")
            return {'Role': 'NO_CONTENT_COPIED'}
        
        # Extract employment information using selected Ollama model
        employment_data = extract_with_ollama(page_content, model_config)
        
        if employment_data and employment_data.get('Role') != 'N/A':
            return employment_data
        else:
            logging.warning(f"⚠️ No employment data found for {url}")
            return {'Role': 'EXPERIENCE_NOT_FOUND'}
            
    except Exception as e:
        logging.error(f"❌ Error processing {url}: {e}")
        return {'Role': 'ERROR_PROCESSING'}

def check_permissions():
    """Check if the script has necessary permissions on macOS."""
    logging.info("🔐 Checking macOS permissions...")
    
    # Test if we can control the screen
    try:
        # Try to get screen size
        screen_width, screen_height = pyautogui.size()
        logging.info(f"✅ Screen control available ({screen_width}x{screen_height})")
        
        # Test if we can access clipboard
        test_text = "permission_test"
        pyperclip.copy(test_text)
        if pyperclip.paste() == test_text:
            logging.info("✅ Clipboard access available")
        else:
            logging.warning("⚠️ Clipboard access might be limited")
        
        return True
        
    except Exception as e:
        logging.error(f"❌ Permission error: {e}")
        print("\n" + "="*60)
        print("🔐 PERMISSION REQUIRED")
        print("="*60)
        print("This script needs accessibility permissions to control your Mac.")
        print("\nTo grant permissions:")
        print("1. Go to System Preferences > Security & Privacy > Privacy")
        print("2. Click 'Accessibility' in the left sidebar")
        print("3. Click the lock icon and enter your password")
        print("4. Add Terminal (or your Python environment) to the list")
        print("5. Make sure it's checked")
        print("\nRestart the script after granting permissions.")
        print("="*60)
        return False

def main():
    """Main execution function with UI automation and model selection."""
    
    # Check permissions first
    if not check_permissions():
        return
    
    # Interactive model selection
    selected_model = select_model()
    
    # Test Ollama connection with selected model
    if not test_ollama_connection(selected_model["name"]):
        print(f"\n❌ Ollama connection failed for model: {selected_model['name']}!")
        print("Please ensure:")
        print("1. Ollama is installed and running (ollama serve)")
        print(f"2. The model is installed (ollama pull {selected_model['name']})")
        print("3. Ollama is accessible at http://localhost:11434")
        return
    
    if not os.path.exists(CSV_FILE_PATH):
        logging.error(f"File '{CSV_FILE_PATH}' not found.")
        return

    try:
        df = pd.read_csv(CSV_FILE_PATH, encoding='latin-1')
    except Exception as e:
        logging.error(f"Error reading CSV: {e}")
        return

    if LINKEDIN_URL_COLUMN not in df.columns:
        logging.error(f"Column '{LINKEDIN_URL_COLUMN}' not found.")
        return

    # Setup DataFrame columns
    new_columns = ['Role', 'Company', 'Start Date', 'End Date', 'Employment Type', 'Currently Employed']
    for col in new_columns:
        if col not in df.columns:
            df[col] = pd.Series(dtype='string')
        else:
            df[col] = df[col].astype('string')

    print("\n" + "="*60)
    print(f"🤖 LinkedIn UI Automation with {selected_model['display_name']}")
    print("="*60)
    print(f"🔧 Model: {selected_model['name']}")
    print(f"🔧 API: {'Chat' if selected_model['use_chat_api'] else 'Generate'}")
    print("="*60)
    print("⚠️  IMPORTANT SETUP:")
    print("1. Make sure Google Chrome is installed")
    print("2. Log into LinkedIn manually in Chrome")
    print("3. Keep the Chrome window visible (don't minimize)")
    print("4. Don't use your computer while the script is running")
    print("5. Move mouse to top-left corner to stop (FAILSAFE)")
    print("="*60)
    
    input("Press Enter when ready to start processing profiles...")
    
    processed_count = 0
    
    try:
        for index, row in df.iterrows():
            # Skip if already processed
            if pd.notna(row.get('Role')) and str(row.get('Role')).strip() and str(row.get('Role')).strip() != 'nan':
                logging.info(f"⏭️  Skipping row {index + 2}: Already processed")
                continue

            linkedin_url = row[LINKEDIN_URL_COLUMN]
            if pd.isna(linkedin_url) or not str(linkedin_url).startswith("http"):
                logging.warning(f"⏭️  Skipping row {index + 2}: Invalid URL")
                continue

            # Process the profile using UI automation with selected model
            employment_data = process_linkedin_profile_ui(linkedin_url, index + 2, selected_model)

            # Update DataFrame
            if employment_data:
                # Map the extracted data to DataFrame columns
                column_map = {
                    'Role': 'Role',
                    'Company': 'Company', 
                    'Start': 'Start Date',
                    'End': 'End Date',
                    'Type': 'Employment Type',
                    'Currently employed': 'Currently Employed'
                }
                
                for key, value in employment_data.items():
                    if key in column_map:
                        df.loc[index, column_map[key]] = value

            # Save progress after each profile
            df.to_csv(CSV_FILE_PATH, index=False, encoding='utf-8')
            processed_count += 1
            
            logging.info(f"💾 Progress saved. Processed {processed_count} profiles so far.")

            # Human-like delay between profiles
            if processed_count % 5 == 0:  # Longer break every 5 profiles
                break_time = random.uniform(30, 60)
                logging.info(f"☕ Taking a {break_time:.1f}s break...")
                time.sleep(break_time)
            else:
                # Regular delay between profiles
                delay = random.uniform(10, 20)
                logging.info(f"⏳ Waiting {delay:.1f}s before next profile...")
                time.sleep(delay)

    except KeyboardInterrupt:
        logging.info("🛑 Script interrupted by user")
    except pyautogui.FailSafeException:
        logging.info("🛑 Script stopped by moving mouse to corner (failsafe)")
    except Exception as e:
        logging.error(f"❌ Unexpected error: {e}")
    finally:
        # Save final results
        df.to_csv(CSV_FILE_PATH, index=False, encoding='utf-8')
        logging.info(f"💾 Final data saved to {CSV_FILE_PATH}")
        logging.info(f"📊 Total processed: {processed_count} profiles")
        print(f"\n✅ Script completed! Processed {processed_count} profiles using {selected_model['display_name']}.")

if __name__ == "__main__":
    main()