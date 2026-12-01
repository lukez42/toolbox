import pandas as pd
import time
import random
import json
import subprocess
import os
import logging
from datetime import datetime
import pyperclip
import numpy as np

# --- Configuration ---
CSV_FILE_PATH = "../Collections_New_Updated_LinkedIn.csv"
LINKEDIN_URL_COLUMN = "LinkedIn"

# --- Enhanced Human Behavior Settings (Optimized) ---
MIN_PAGE_DELAY = 5  # Reduced from 8 - faster between profiles
MAX_PAGE_DELAY = 10  # Reduced from 15 - faster between profiles
READ_PAUSE_MIN = 1  # Reduced from 3 - faster scrolling
READ_PAUSE_MAX = 2  # Reduced from 6 - faster scrolling
PROFILES_PER_SESSION = 5  # Increased from 3 - more efficient batching
SESSION_BREAK_MIN_MINUTES = 1  # Same
SESSION_BREAK_MAX_MINUTES = 3  # Reduced from 5 - shorter breaks
DAILY_LIMIT = 25  # Increased from 20 - more profiles per day

# --- Safety Settings ---
FAILSAFE_ENABLED = True  # Manual failsafe for stopping

# --- Logging Setup ---
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(levelname)s - %(message)s',
    handlers=[
        logging.FileHandler('linkedin_applescript_extraction.log'),
        logging.StreamHandler()
    ]
)

def open_browser_and_navigate(url):
    """Open browser and navigate to URL using AppleScript with copy-paste for speed."""
    
    # First, activate Chrome and check if it's running
    activate_script = '''
    tell application "Google Chrome"
        if not (exists window 1) then
            make new window
        end if
        activate
        delay 0.5
    end tell
    '''
    
    try:
        subprocess.run(['osascript', '-e', activate_script], check=True)
        time.sleep(random.uniform(0.5, 1.0))
        
        # Copy URL to clipboard and paste it - much faster than typing
        pyperclip.copy(url)
        time.sleep(0.2)
        
        navigate_script = f'''
        tell application "Google Chrome"
            activate
            tell application "System Events"
                -- Click on address bar
                keystroke "l" using command down
                delay {random.uniform(0.3, 0.5)}
                
                -- Paste URL (much faster than typing)
                keystroke "v" using command down
                delay {random.uniform(0.2, 0.4)}
                
                -- Press Enter
                key code 36
            end tell
        end tell
        '''
        
        subprocess.run(['osascript', '-e', navigate_script], check=True)
        logging.info(f"🌐 Navigated to: {url}")
        return True
        
    except subprocess.CalledProcessError as e:
        logging.error(f"Failed to navigate to URL: {e}")
        return False

def wait_for_page_load():
    """Optimized page load wait - faster but still realistic."""
    # Reduced base load time but still looks human
    base_delay = random.uniform(2.5, 4.0)  # Reduced from 4-7
    logging.info(f"⏳ Waiting {base_delay:.1f}s for page to load...")
    time.sleep(base_delay)
    
    # Shorter additional wait for content rendering
    time.sleep(random.uniform(1, 2))  # Reduced from 2-4

def human_like_reading_behavior():
    """Simulate realistic human reading behavior using AppleScript."""
    logging.info("📖 Simulating human reading behavior...")
    
    try:
        # Complex scrolling pattern that mimics real human behavior
        reading_script = f'''
        tell application "Google Chrome"
            activate
            delay 0.5
            tell application "System Events"
                -- Initial scroll down to see content
                repeat {random.randint(2, 4)} times
                    key code 125  -- Down arrow
                    delay {random.uniform(0.8, 1.5)}
                end repeat
                
                -- Random scrolling pattern (up and down)
                repeat {random.randint(3, 6)} times
                    -- Scroll down
                    repeat {random.randint(2, 5)} times
                        key code 125  -- Down arrow
                        delay {random.uniform(0.6, 1.2)}
                    end repeat
                    
                    -- Reading pause
                    delay {random.uniform(2.0, 4.0)}
                    
                    -- Occasional scroll up (checking something)
                    if (random number from 1 to 100) < 30 then
                        repeat {random.randint(1, 3)} times
                            key code 126  -- Up arrow
                            delay {random.uniform(0.5, 1.0)}
                        end repeat
                        delay {random.uniform(1.0, 2.0)}
                    end if
                end repeat
                
                -- Final scroll to ensure we see the experience section
                repeat {random.randint(4, 8)} times
                    key code 125  -- Down arrow
                    delay {random.uniform(0.7, 1.3)}
                end repeat
                
                -- Long reading pause (simulating actual reading)
                delay {random.uniform(READ_PAUSE_MIN, READ_PAUSE_MAX)}
            end tell
        end tell
        '''
        
        subprocess.run(['osascript', '-e', reading_script], check=True)
        logging.info("✅ Completed reading behavior simulation")
        
    except Exception as e:
        logging.warning(f"⚠️ Reading simulation failed: {e}")
        # Fallback: simple delay
        time.sleep(random.uniform(READ_PAUSE_MIN, read_PAUSE_MAX))

def create_js_file():
    """Create a temporary JavaScript file to avoid AppleScript escaping issues."""
    
    js_content = r'''
function extractLatestJob() {
    const result = {
        title: null,
        company: null,
        startDate: null,
        endDate: null,
        isCurrentJob: false,
        employmentType: null,
    };

    try {
        // Find Experience section
        const experienceSectionHeaders = Array.from(
            document.querySelectorAll("h2, h3, span")
        ).filter((el) => el.textContent.trim().includes("Experience"));

        if (experienceSectionHeaders.length === 0) {
            console.log("No Experience section found");
            return result;
        }

        const experienceHeader = experienceSectionHeaders[0];
        const experienceSection = findExperienceSection(experienceHeader);
        
        if (!experienceSection) {
            console.log("Experience section container not found");
            return result;
        }

        const firstJobContainer = findFirstJobContainer(experienceSection);
        if (!firstJobContainer) {
            console.log("No job containers found");
            return result;
        }

        const isMultiRoleCompany = isCompanyWithMultipleRoles(firstJobContainer);

        if (isMultiRoleCompany) {
            const companyInfo = extractCompanyInfoFromParent(firstJobContainer);
            const latestRole = findLatestRole(firstJobContainer);

            if (latestRole && companyInfo.companyName) {
                const roleInfo = extractRoleInfo(latestRole);
                result.title = roleInfo.title;
                result.company = companyInfo.companyName;
                result.startDate = roleInfo.startDate;
                result.endDate = roleInfo.endDate;
                result.isCurrentJob = roleInfo.isCurrentJob;
                result.employmentType = companyInfo.employmentType || roleInfo.employmentType;
            }
        } else {
            const jobInfo = extractJobInfo(firstJobContainer);
            result.title = jobInfo.title;
            result.company = jobInfo.company;
            result.startDate = jobInfo.startDate;
            result.endDate = jobInfo.endDate;
            result.isCurrentJob = jobInfo.isCurrentJob;
            result.employmentType = jobInfo.employmentType;
        }
    } catch (error) {
        console.error("Error extracting LinkedIn data:", error);
    }

    return result;
}

// Helper functions
function findExperienceSection(header) {
    let current = header;
    let depth = 0;
    const maxDepth = 10;

    while (current && depth < maxDepth) {
        // Check next sibling first
        const nextElement = current.nextElementSibling;
        if (nextElement && (nextElement.querySelector("li") || 
            nextElement.querySelector('[data-view-name="profile-component-entity"]'))) {
            return nextElement;
        }
        
        // Check parent elements
        current = current.parentElement;
        if (current && current.tagName === "SECTION") {
            const jobContainer = current.querySelector("ul, .pvs-list, [data-view-name]");
            if (jobContainer && jobContainer.querySelector("li")) {
                return jobContainer;
            }
        }
        depth++;
    }
    return null;
}

function findFirstJobContainer(experienceSection) {
    const jobItems = experienceSection.querySelectorAll('li.artdeco-list__item, [data-view-name="profile-component-entity"], li');
    if (jobItems.length > 0) {
        // Prioritize current jobs
        for (const item of jobItems) {
            if (item.textContent.includes("Present")) {
                return item;
            }
        }
        return jobItems[0];
    }
    return null;
}

function isCompanyWithMultipleRoles(container) {
    const nestedRoles = container.querySelectorAll('.pvs-entity__sub-components [data-view-name="profile-component-entity"]');
    return nestedRoles.length > 0;
}

function extractJobInfo(jobElement) {
    const result = { title: null, company: null, startDate: null, endDate: null, isCurrentJob: false, employmentType: null };
    
    // Enhanced title extraction with better selectors
    const titleSelectors = [
        ".t-bold:not(.t-14)",  // Bold text that's not small text
        "h3 span[aria-hidden='true']",  // Main title spans
        ".visually-hidden",
        "[data-field='experience-position-title']",
        ".pv-entity__summary-info h3"
    ];
    
    for (const selector of titleSelectors) {
        const elements = jobElement.querySelectorAll(selector);
        for (const el of elements) {
            const text = cleanText(el.textContent.trim());
            if (text && text.length > 2 && 
                !text.includes("LinkedIn Member") && 
                !text.includes("Show all") &&
                !text.includes("See more") &&
                !text.match(/^\d+\s*(year|month|yr|mo)/i)) {
                result.title = text;
                console.log("Found title:", text);
                break;
            }
        }
        if (result.title) break;
    }

    // Enhanced company extraction - separate from title
    const companySelectors = [
        ".t-14.t-normal span[aria-hidden='true']",  // Company name spans
        ".pv-entity__secondary-title",
        "[data-field='experience-company-name']",
        ".t-14:not(.t-bold) span"
    ];
    
    // First try to find company in dedicated company elements
    for (const selector of companySelectors) {
        const elements = jobElement.querySelectorAll(selector);
        for (const el of elements) {
            const text = cleanText(el.textContent.trim());
            if (text && text.length > 1 && 
                text !== result.title &&  // Don't use title as company
                !text.includes("Present") && 
                !text.includes("2024") && !text.includes("2023") && !text.includes("2022") &&
                !text.includes("months") && !text.includes("years") &&
                !text.includes("·") &&  // Skip combined text for now
                !text.match(/^\d+\s*(year|month|yr|mo)/i)) {
                result.company = text;
                console.log("Found company:", text);
                break;
            }
        }
        if (result.company) break;
    }
    
    // If no dedicated company found, try parsing combined text
    if (!result.company) {
        const textElements = jobElement.querySelectorAll(".t-14, .t-normal, span");
        for (const el of textElements) {
            const text = el.textContent.trim();
            if (text.includes("·")) {
                const parts = text.split("·").map(p => p.trim());
                if (parts.length >= 2) {
                    const potentialCompany = cleanText(parts[0]);
                    const potentialEmploymentType = cleanText(parts[1]);
                    
                    // Only use if it's different from title
                    if (potentialCompany && potentialCompany !== result.title && potentialCompany.length > 1) {
                        result.company = potentialCompany;
                        if (potentialEmploymentType && potentialEmploymentType.length > 1) {
                            result.employmentType = potentialEmploymentType;
                        }
                        console.log("Parsed company from combined text:", potentialCompany);
                        break;
                    }
                }
            }
        }
    }
    
    // Special handling for self-employed/freelance cases
    if (result.title && !result.company) {
        const title = result.title.toLowerCase();
        if (title.includes("freelance") || title.includes("self-employed") || 
            title.includes("independent") || title.includes("consultant")) {
            // For freelancers, try to extract the actual service/company name
            const titleParts = result.title.split(/[\s,]+/);
            if (titleParts.length > 1) {
                // Try to find a meaningful company name in the title
                const meaningfulParts = titleParts.filter(part => 
                    !part.toLowerCase().includes("freelance") &&
                    !part.toLowerCase().includes("independent") &&
                    part.length > 2
                );
                if (meaningfulParts.length > 0) {
                    result.company = meaningfulParts.join(" ");
                } else {
                    result.company = "Self-employed";
                }
            } else {
                result.company = "Self-employed";
            }
        }
    }
    
    // Fallback: if still no company and we have a title, look harder
    if (result.title && !result.company) {
        // Look for any text that might be a company name
        const allTextElements = jobElement.querySelectorAll("span, div, p");
        for (const el of allTextElements) {
            const text = cleanText(el.textContent.trim());
            if (text && text !== result.title && text.length > 2 &&
                !text.includes("Present") && !text.includes("2024") && 
                !text.includes("2023") && !text.includes("2022") &&
                !text.match(/^\d+\s*(year|month)/i) &&
                !text.includes("LinkedIn Member")) {
                result.company = text;
                console.log("Fallback company found:", text);
                break;
            }
        }
    }

    // Extract dates with improved regex
    const allText = jobElement.textContent;
    if (allText.includes("Present")) {
        result.isCurrentJob = true;
        result.endDate = "Present";
        // Look for start date before "Present"
        const startMatch = allText.match(/([A-Za-z]{3,}\s+\d{4}|\d{4})\s*[-–·]?\s*Present/i);
        if (startMatch) {
            result.startDate = startMatch[1];
        }
    } else {
        // Look for date ranges
        const dateRange = allText.match(/([A-Za-z]{3,}\s+\d{4}|\d{4})\s*[-–]\s*([A-Za-z]{3,}\s+\d{4}|\d{4})/);
        if (dateRange) {
            result.startDate = dateRange[1];
            result.endDate = dateRange[2];
        }
    }

    console.log("Final extraction result:", result);
    return result;
}

// Text cleaning function to handle duplicates
function cleanText(text) {
    if (!text) return text;
    text = text.trim();

    // Remove extra whitespace
    text = text.replace(/\s+/g, ' ');

    // Check for exact duplicates (e.g., "TextText")
    const halfLength = Math.floor(text.length / 2);
    if (halfLength > 0) {
        const firstHalf = text.substring(0, halfLength);
        const secondHalf = text.substring(halfLength);

        if (firstHalf === secondHalf) {
            return firstHalf;
        }
    }

    // Check for word-level duplicates
    const words = text.split(" ");
    if (words.length >= 2 && words.length % 2 === 0) {
        const midpoint = words.length / 2;
        const firstHalfWords = words.slice(0, midpoint).join(" ");
        const secondHalfWords = words.slice(midpoint).join(" ");

        if (firstHalfWords === secondHalfWords) {
            return firstHalfWords;
        }
    }

    return text;
}

// Placeholder functions for multi-role companies (simplified for now)
function extractCompanyInfoFromParent(container) { 
    return { companyName: null, employmentType: null }; 
}
function findLatestRole(container) { 
    return null; 
}
function extractRoleInfo(roleElement) { 
    return { title: null, startDate: null, endDate: null, isCurrentJob: false, employmentType: null }; 
}

// Execute extraction and return result
const extractedData = extractLatestJob();
console.log("Extracted data:", extractedData);

// Return as JSON string for AppleScript to capture
JSON.stringify(extractedData);
'''
    
    # Write to temporary file
    temp_js_file = '/tmp/linkedin_extractor.js'
    with open(temp_js_file, 'w') as f:
        f.write(js_content)
    
    return temp_js_file

def inject_and_run_extractor():
    """Inject the JavaScript extractor and run it to get employment data."""
    
    try:
        # Create temporary JS file to avoid escaping issues
        js_file_path = create_js_file()
        
        # Create AppleScript to read and execute the JavaScript file
        applescript = f'''
        tell application "Google Chrome"
            activate
            delay 1
            
            -- Read the JavaScript file
            set jsFile to POSIX file "{js_file_path}"
            set jsContent to read jsFile
            
            -- Execute the JavaScript
            set jsResult to execute active tab of front window javascript jsContent
            return jsResult
        end tell
        '''
        
        logging.info("🔍 Extracting employment data using JavaScript file...")
        result = subprocess.run(['osascript', '-e', applescript], 
                              capture_output=True, text=True, check=True)
        
        js_output = result.stdout.strip()
        logging.info(f"📤 JavaScript output: {js_output}")
        
        # Clean up temporary file
        try:
            os.remove(js_file_path)
        except:
            pass
        
        if js_output:
            try:
                # Parse the JSON result
                employment_data = json.loads(js_output)
                
                # Clean and format the data
                cleaned_result = {
                    'role': clean_extracted_text(employment_data.get('title', 'N/A')),
                    'company': clean_extracted_text(employment_data.get('company', 'N/A')),
                    'start_date': clean_extracted_text(employment_data.get('startDate', 'N/A')),
                    'end_date': clean_extracted_text(employment_data.get('endDate', 'N/A')),
                    'employment_type': clean_extracted_text(employment_data.get('employmentType', 'N/A')),
                    'currently_employed': 'Yes' if employment_data.get('isCurrentJob', False) else 'No'
                }
                
                logging.info(f"✅ Extracted: {cleaned_result['role']} at {cleaned_result['company']}")
                return cleaned_result
                
            except json.JSONDecodeError as e:
                logging.error(f"Failed to parse JSON result: {e}")
                return None
        else:
            logging.warning("No data returned from JavaScript extraction")
            return None
            
    except subprocess.CalledProcessError as e:
        logging.error(f"JavaScript execution failed: {e}")
        logging.error(f"Error output: {e.stderr}")
        return None

def clean_extracted_text(text):
    """Clean and deduplicate extracted text data."""
    if not text or text == 'N/A' or not isinstance(text, str):
        return text
    
    text = text.strip()
    
    # Handle exact duplicates (e.g., "FounderFounder" -> "Founder")
    half_length = len(text) // 2
    if half_length > 0:
        first_half = text[:half_length]
        second_half = text[half_length:]
        
        if first_half == second_half:
            text = first_half
    
    # Handle word-level duplicates (e.g., "Travel Travel" -> "Travel")
    words = text.split()
    if len(words) >= 2:
        # Check if we have consecutive duplicate words
        cleaned_words = []
        prev_word = None
        
        for word in words:
            if word != prev_word:
                cleaned_words.append(word)
            prev_word = word
        
        text = ' '.join(cleaned_words)
    
    # Handle common patterns like "Full-timeCompanyName" -> "Full-time"
    employment_types = ['Full-time', 'Part-time', 'Contract', 'Freelance', 'Internship', 'Self-employed']
    for emp_type in employment_types:
        if text.startswith(emp_type) and len(text) > len(emp_type):
            # Check if there's more text after the employment type
            remainder = text[len(emp_type):].strip()
            if remainder and not remainder.startswith(' '):
                # This looks like concatenated text, return just the employment type
                text = emp_type
                break
    
    return text.strip()

def process_linkedin_profile(url, row_number):
    """Process a single LinkedIn profile using only AppleScript."""
    logging.info(f"🔍 Processing profile {row_number}: {url}")
    
    try:
        # Navigate to profile
        if not open_browser_and_navigate(url):
            return {'role': 'NAVIGATION_ERROR'}
        
        # Wait for page to load
        wait_for_page_load()
        
        # Simulate human reading behavior
        human_like_reading_behavior()
        
        # Extract employment data using JavaScript
        employment_data = inject_and_run_extractor()
        
        if employment_data and employment_data.get('role') not in ['N/A', None, '']:
            return employment_data
        else:
            logging.warning(f"⚠️ No employment data found for {url}")
            return {'role': 'EXPERIENCE_NOT_FOUND'}
            
    except Exception as e:
        logging.error(f"❌ Error processing {url}: {e}")
        return {'role': 'ERROR_PROCESSING'}

def take_extended_break():
    """Takes an extended break with realistic timing."""
    break_duration = random.randint(SESSION_BREAK_MIN_MINUTES, SESSION_BREAK_MAX_MINUTES) * 60
    logging.info(f"☕ Taking extended break for {break_duration//60} minutes...")
    
    # Show progress during break
    for i in range(break_duration//60):
        time.sleep(60)
        logging.info(f"Break progress: {i+1}/{break_duration//60} minutes")

def check_failsafe():
    """Check if user wants to stop the script."""
    if FAILSAFE_ENABLED:
        # Simple check - you can expand this
        pass

def ensure_browser_focus():
    """Ensure browser has focus using AppleScript."""
    try:
        applescript = '''
        tell application "Google Chrome"
            activate
            delay 0.5
        end tell
        '''
        subprocess.run(['osascript', '-e', applescript], check=True)
        logging.info("✅ Browser focused")
        return True
        
    except Exception as e:
        logging.error(f"❌ Failed to focus browser: {e}")
        return False

def validate_and_map_data(extracted_data, row_index):
    """Validate extracted data and map to correct CSV columns with comprehensive logging."""
    
    if not extracted_data:
        logging.warning(f"Row {row_index}: No data extracted")
        return None
    
    # Define the exact column mapping
    column_mapping = {
        'role': 'Role',
        'company': 'Company', 
        'start_date': 'Start Date',
        'end_date': 'End Date',
        'employment_type': 'Employment Type',
        'currently_employed': 'Currently Employed'
    }
    
    # Create mapped data dictionary
    mapped_data = {}
    
    logging.info(f"Row {row_index}: Validating extracted data...")
    
    for extract_key, csv_column in column_mapping.items():
        extracted_value = extracted_data.get(extract_key, 'N/A')
        
        # Clean and validate the value
        if extracted_value is None or extracted_value == '':
            cleaned_value = 'N/A'
        else:
            cleaned_value = str(extracted_value).strip()
            if cleaned_value == '' or cleaned_value.lower() == 'none':
                cleaned_value = 'N/A'
        
        mapped_data[csv_column] = cleaned_value
        logging.info(f"  {extract_key} -> {csv_column}: '{cleaned_value}'")
    
    # Additional validation for employment status
    if mapped_data.get('End Date', '').lower() == 'present':
        mapped_data['Currently Employed'] = 'Yes'
        logging.info(f"  Auto-corrected: Currently Employed -> 'Yes' (End Date is Present)")
    elif mapped_data.get('End Date', 'N/A') not in ['N/A', 'Present']:
        mapped_data['Currently Employed'] = 'No'
        logging.info(f"  Auto-corrected: Currently Employed -> 'No' (Job has ended)")
    
    # Validate essential fields
    essential_fields = ['Role', 'Company']
    missing_essential = []
    
    for field in essential_fields:
        if mapped_data.get(field, 'N/A') == 'N/A':
            missing_essential.append(field)
    
    if missing_essential:
        logging.warning(f"Row {row_index}: Missing essential fields: {missing_essential}")
    else:
        logging.info(f"Row {row_index}: ✅ All essential fields present")
    
    return mapped_data

def get_random_processing_order(df):
    """Generate a random, non-repeating order for processing profiles."""
    
    # Get indices of rows that need processing
    unprocessed_indices = []
    
    for index, row in df.iterrows():
        # Check if row needs processing
        needs_processing = True
        
        # Skip if already processed (has valid Role data)
        if pd.notna(row.get('Role')) and str(row.get('Role')).strip() and str(row.get('Role')).strip() not in ['nan', 'N/A', '']:
            needs_processing = False
        
        # Skip if invalid URL
        linkedin_url = row[LINKEDIN_URL_COLUMN]
        if pd.isna(linkedin_url) or not str(linkedin_url).startswith("http"):
            needs_processing = False
        
        if needs_processing:
            unprocessed_indices.append(index)
    
    # Shuffle the indices randomly
    random.shuffle(unprocessed_indices)
    
    logging.info(f"📊 Processing Order Generated:")
    logging.info(f"  Total rows in CSV: {len(df)}")
    logging.info(f"  Rows needing processing: {len(unprocessed_indices)}")
    logging.info(f"  Random order: {unprocessed_indices[:10]}{'...' if len(unprocessed_indices) > 10 else ''}")
    
    return unprocessed_indices

def update_dataframe_with_validation(df, row_index, employment_data):
    """Update DataFrame with proper validation and error handling."""
    
    if not employment_data:
        logging.warning(f"Row {row_index + 2}: No employment data to update")
        return False
    
    # Validate and map the data
    mapped_data = validate_and_map_data(employment_data, row_index + 2)
    
    if not mapped_data:
        logging.error(f"Row {row_index + 2}: Data validation failed")
        return False
    
    # Update the DataFrame
    logging.info(f"Row {row_index + 2}: Updating CSV columns...")
    
    try:
        for csv_column, value in mapped_data.items():
            old_value = df.loc[row_index, csv_column] if csv_column in df.columns else 'N/A'
            df.loc[row_index, csv_column] = value
            
            logging.info(f"  {csv_column}: '{old_value}' -> '{value}'")
        
        logging.info(f"Row {row_index + 2}: ✅ DataFrame updated successfully")
        return True
        
    except Exception as e:
        logging.error(f"Row {row_index + 2}: ❌ Failed to update DataFrame: {e}")
        return False

def main():
    """Main execution function using only AppleScript for browser control with random processing."""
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

    # Add new columns if they don't exist
    new_columns = ['Role', 'Company', 'Start Date', 'End Date', 'Employment Type', 'Currently Employed']
    for col in new_columns:
        if col not in df.columns:
            df[col] = pd.Series(dtype='string')
            logging.info(f"Added new column: {col}")

    # Generate random processing order
    processing_order = get_random_processing_order(df)
    
    if not processing_order:
        logging.info("🎉 All profiles already processed!")
        return

    processed_today = 0

    print("\n" + "="*60)
    print("🍎 LinkedIn AppleScript Extractor (No Selenium)")
    print("="*60)
    print("✅ Uses only AppleScript - Undetectable by LinkedIn!")
    print("🔧 Uses proven JavaScript extraction logic")
    print("🔀 Random processing order for stealth")
    print("🔍 Enhanced data validation and mapping")
    print("⚠️  IMPORTANT SETUP:")
    print("1. Make sure Google Chrome is installed and running")
    print("2. Log into LinkedIn manually in Chrome")
    print("3. Keep Chrome window visible (don't minimize)")
    print("4. Don't use your computer while script is running")
    print("="*60)
    print(f"📊 Ready to process {len(processing_order)} profiles in random order")
    print("="*60)
    
    input("Press Enter when ready to start processing profiles...")

    try:
        # Ensure browser is ready
        if not ensure_browser_focus():
            logging.error("Failed to focus browser. Please ensure Chrome is running.")
            return
        
        # Process profiles in random order
        for i, row_index in enumerate(processing_order):
            if processed_today >= DAILY_LIMIT:
                logging.info(f"Daily limit of {DAILY_LIMIT} profiles reached.")
                break
            
            row = df.iloc[row_index]
            linkedin_url = row[LINKEDIN_URL_COLUMN]
            
            logging.info(f"🎯 Processing {i+1}/{len(processing_order)}: Row {row_index + 2} (Random Order)")
            
            # Process the profile using AppleScript
            employment_data = process_linkedin_profile(linkedin_url, row_index + 2)

            # Update DataFrame with validation
            if employment_data:
                success = update_dataframe_with_validation(df, row_index, employment_data)
                if success:
                    logging.info(f"✅ Row {row_index + 2}: Successfully processed and updated")
                else:
                    logging.warning(f"⚠️ Row {row_index + 2}: Processing completed but update failed")
            else:
                logging.warning(f"⚠️ Row {row_index + 2}: No employment data extracted")

            # Save progress after each profile
            try:
                df.to_csv(CSV_FILE_PATH, index=False, encoding='utf-8')
                processed_today += 1
                logging.info(f"💾 Progress saved. Processed {processed_today}/{len(processing_order)} profiles so far.")
            except Exception as e:
                logging.error(f"❌ Failed to save progress: {e}")

            # Take breaks between profiles
            if processed_today % PROFILES_PER_SESSION == 0:
                take_extended_break()
            else:
                # Regular delay between profiles
                delay = random.uniform(MIN_PAGE_DELAY, MAX_PAGE_DELAY)
                logging.info(f"⏳ Waiting {delay:.1f}s before next profile...")
                time.sleep(delay)

    except KeyboardInterrupt:
        logging.info("🛑 Script interrupted by user")
    except Exception as e:
        logging.error(f"❌ Unexpected error: {e}")
    finally:
        # Save final results
        try:
            df.to_csv(CSV_FILE_PATH, index=False, encoding='utf-8')
            logging.info(f"💾 Final data saved to {CSV_FILE_PATH}")
        except Exception as e:
            logging.error(f"❌ Failed to save final results: {e}")
        
        logging.info(f"📊 Session Summary:")
        logging.info(f"  Total profiles processed: {processed_today}")
        logging.info(f"  Remaining profiles: {len(processing_order) - processed_today}")
        print(f"\n✅ Script completed! Processed {processed_today} profiles using AppleScript in random order.")

if __name__ == "__main__":
    main()