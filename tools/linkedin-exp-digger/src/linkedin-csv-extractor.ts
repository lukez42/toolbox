import { chromium, Browser, Page } from "playwright";
import * as fs from "fs";
import * as path from "path";
import * as Papa from "papaparse";

// Configuration
const INPUT_CSV_PATH = "./data/input.csv"; // Path to your input CSV file
const OUTPUT_CSV_PATH = "./data/output.csv"; // Path to save the output CSV
const LINKEDIN_URL_COLUMN = "Linkedin"; // Column name containing LinkedIn profile URLs
const HEADLESS_MODE = false; // Set to true for production, false for testing
const DEBUG_MODE = false; // Set to true for extra logging

// Human-like behavior settings
const MIN_PROFILES_PER_SESSION = 3;  // Minimum profiles to process before taking a break
const MAX_PROFILES_PER_SESSION = 8;  // Maximum profiles to process before taking a break
const SESSION_BREAK_MIN = 5 * 60000;  // Minimum break time in ms (5 minutes)
const SESSION_BREAK_MAX = 15 * 60000; // Maximum break time in ms (15 minutes)
const PROFILE_VIEW_MIN = 15000;      // Minimum time to view a profile in ms (15 seconds)
const PROFILE_VIEW_MAX = 45000;      // Maximum time to view a profile in ms (45 seconds)

// Interface for job information
interface JobInfo {
  title: string | null;
  company: string | null;
  startDate: string | null;
  endDate: string | null;
  isCurrentJob: boolean;
  employmentType: string | null;
}

// Interface for CSV row
interface CsvRow {
  [key: string]: string;
}

/**
 * Generate a random integer between min and max (inclusive)
 */
function getRandomInt(min: number, max: number): number {
  return Math.floor(Math.random() * (max - min + 1)) + min;
}

/**
 * Add human-like delay between actions
 */
async function humanDelay(minMs = 500, maxMs = 3000): Promise<void> {
  const delay = getRandomInt(minMs, maxMs);
  await new Promise(resolve => setTimeout(resolve, delay));
}

/**
 * Perform human-like scrolling on a page
 */
async function humanScroll(page: Page): Promise<void> {
  // Get page height
  const pageHeight = await page.evaluate(() => document.body.scrollHeight);
  
  // Determine number of scroll actions (random between 2-5)
  const scrollActions = getRandomInt(2, 5);
  const scrollDistance = pageHeight / scrollActions;
  
  let currentPosition = 0;
  
  // Perform scrolling with pauses
  for (let i = 0; i < scrollActions; i++) {
    // Scroll down with some randomness in distance
    currentPosition += scrollDistance * (0.8 + Math.random() * 0.4);
    await page.evaluate((position) => {
      window.scrollTo({
        top: position,
        behavior: 'smooth'
      });
    }, currentPosition);
    
    // Human-like pause between scrolls
    await humanDelay(1000, 3000);
  }
  
  // Sometimes scroll back up a bit
  if (Math.random() > 0.6) {
    await page.evaluate((position) => {
      window.scrollTo({
        top: position * 0.7,
        behavior: 'smooth'
      });
    }, currentPosition);
    
    await humanDelay(1000, 2000);
  }
}

/**
 * Perform random mouse movements
 */
async function randomMouseMovements(page: Page): Promise<void> {
  // Get viewport size
  const viewportSize = page.viewportSize();
  if (!viewportSize) return;
  
  const { width, height } = viewportSize;
  
  // Perform 2-4 random mouse movements
  const movements = getRandomInt(2, 4);
  
  for (let i = 0; i < movements; i++) {
    const x = getRandomInt(0, width);
    const y = getRandomInt(0, height);
    
    await page.mouse.move(x, y);
    await humanDelay(300, 1200);
  }
}

/**
 * Extract job information from LinkedIn using the provided script
 */
async function extractJobInfoFromPage(page: Page): Promise<JobInfo> {
  // Function to extract LinkedIn data - use correct path to script in utils directory
  const extractLatestJobFn = fs.readFileSync(
    path.join(__dirname, "utils/extractLatestJob.js"),
    "utf8"
  );

  // Execute the script in the context of the page and return the result
  return await page.evaluate(`
    ${extractLatestJobFn}
    extractLatestJob();
  `);
}

/**
 * Check if a LinkedIn URL is valid and fix it if needed
 */
function validateAndFixLinkedInUrl(url: string): string | null {
  if (!url) return null;
  
  let processedUrl = url.trim();
  
  // Check if it's a LinkedIn URL (with any country subdomain)
  const isLinkedInUrl = processedUrl.includes("linkedin.com") || 
                        /\w+\.linkedin\.com/.test(processedUrl);
  
  if (!isLinkedInUrl) return null;
  
  // Check if the URL has a protocol prefix
  if (!processedUrl.startsWith("http://") && !processedUrl.startsWith("https://")) {
    // Add https protocol
    processedUrl = "https://" + processedUrl;
  }
  
  // Check if it has a profile path (/in/ or /pub/)
  const hasProfilePath = processedUrl.includes("/in/") || processedUrl.includes("/pub/");
  
  if (!hasProfilePath) return null;
  
  return processedUrl;
}

/**
 * Check if the page is a valid LinkedIn profile by looking for non-existent page markers
 */
async function isValidProfile(page: Page): Promise<boolean> {
  try {
    // Check if the page has non-existent markers
    const isInvalidPage = await page.evaluate(() => {
      // Common text and elements on non-existent profile pages
      const nonExistentMarkers = [
        "This page doesn't exist",
        "Please check your URL or return to LinkedIn",
        "Page not found",
        "Go to your feed",
        "The account you're looking for doesn't exist",
        "This profile doesn't exist"
      ];
      
      const pageText = document.body.innerText;
      
      // Check if any of the non-existent markers are present
      return nonExistentMarkers.some(marker => pageText.includes(marker));
    });
    
    return !isInvalidPage;
  } catch (error) {
    console.log("Error checking profile validity:", error);
    return false;
  }
}

/**
 * Handle user-prompted login process
 */
async function promptUserForLogin(page: Page): Promise<boolean> {
  // Navigate to LinkedIn login page
  await page.goto("https://www.linkedin.com/login", {
    waitUntil: "domcontentloaded"
  });

  console.log("\n=== PLEASE LOG IN TO LINKEDIN ===");
  console.log("1. Enter your LinkedIn credentials in the browser window");
  console.log("2. Complete any verification steps if required (including CAPTCHA/robot verification)");
  console.log("3. The script will continue automatically once you're logged in\n");

  // Small delay to make sure the page is fully loaded and gives the user time to interact
  await new Promise(resolve => setTimeout(resolve, 10000)); // Increased to 10 seconds

  // Give the user time to login (up to 5 minutes)
  const MAX_WAIT_TIME = 300000; // 5 minutes
  const CHECK_INTERVAL = 5000;  // Check every 5 seconds
  const startTime = Date.now();
  
  let lastUrl = page.url();
  let consecutiveSuccessChecks = 0;
  let inChallengeMode = false;
  let challengeDetectedTime = 0;

  while (Date.now() - startTime < MAX_WAIT_TIME) {
    try {
      // Check the current URL to detect navigation
      const currentUrl = page.url();
      
      // If URL has changed, reset the evaluation context
      const urlChanged = currentUrl !== lastUrl;
      if (urlChanged) {
        console.log(`Detected navigation to: ${currentUrl}`);
        lastUrl = currentUrl;
        
        // Wait for page to stabilize after navigation
        await new Promise(resolve => setTimeout(resolve, 2000));
        
        // Check if we've entered or exited a challenge page
        if (currentUrl.includes("linkedin.com/checkpoint/challenge")) {
          inChallengeMode = true;
          challengeDetectedTime = Date.now();
          console.log("\n🔒 LinkedIn security challenge detected!");
          console.log("Please complete the security challenge in the browser window.");
          console.log("The script will wait for you to complete it before continuing.\n");
          
          // Give extra time when a challenge is detected - at least 60 seconds
          await new Promise(resolve => setTimeout(resolve, 5000));
          continue;
        } else if (inChallengeMode && !currentUrl.includes("linkedin.com/checkpoint/challenge")) {
          console.log("✅ Security challenge appears to be completed. Verifying login...");
          inChallengeMode = false;
          
          // Give the page a bit more time to stabilize after completing challenge
          await new Promise(resolve => setTimeout(resolve, 5000));
        }
      }

      // Special handling for security challenge
      if (inChallengeMode) {
        const timeInChallenge = Math.floor((Date.now() - challengeDetectedTime) / 1000);
        console.log(`Still in security challenge... (${timeInChallenge}s elapsed). Please complete it in the browser.`);
        await new Promise(resolve => setTimeout(resolve, CHECK_INTERVAL));
        continue;
      }

      // Check if we're on a page that indicates successful login
      let possiblyLoggedIn = false;
      
      if (
        currentUrl.includes("linkedin.com/feed") || 
        currentUrl.includes("linkedin.com/in/") || 
        currentUrl.includes("linkedin.com/notifications") ||
        currentUrl.includes("linkedin.com/mynetwork") ||
        currentUrl.includes("linkedin.com/jobs") ||
        // Only include checkpoint if NOT in challenge mode
        (currentUrl.includes("linkedin.com/checkpoint/") && !currentUrl.includes("challenge"))
      ) {
        possiblyLoggedIn = true;
      }

      if (possiblyLoggedIn) {
        // Check for login status using a safer method that handles navigation better
        let isLoggedIn = false;
        
        try {
          // Look for common elements that indicate being logged in, without evaluating complex code
          const navBarExists = await page.$('nav.global-nav').then(res => !!res);
          const profileImgExists = await page.$('.global-nav__me-photo, .artdeco-avatar').then(res => !!res);
          const logoExists = await page.$('.global-nav__icon-logo, .linkedin-text').then(res => !!res);
          
          isLoggedIn = navBarExists || profileImgExists || logoExists;
        } catch (checkError) {
          // If there's an error checking elements, the page may still be loading or navigating
          console.log("Waiting for page to stabilize...");
          await new Promise(resolve => setTimeout(resolve, 2000));
          continue;
        }

        if (isLoggedIn) {
          // Instead of immediately returning true, we'll require multiple consecutive successful checks
          // to ensure the page has fully loaded and stabilized
          consecutiveSuccessChecks++;
          
          if (consecutiveSuccessChecks >= 2) {
            console.log("✅ Successfully logged in to LinkedIn");
            // Add an extra waiting period after successful login before starting extraction
            console.log("Waiting a moment before starting profile extraction...");
            await new Promise(resolve => setTimeout(resolve, 10000));
            return true;
          } else {
            console.log("Login detected, verifying...");
            await new Promise(resolve => setTimeout(resolve, 2000));
            continue;
          }
        } else {
          consecutiveSuccessChecks = 0;
        }
      } else {
        consecutiveSuccessChecks = 0;
      }

      // If we're still on the login page, wait for the user to complete login
      if (currentUrl.includes("linkedin.com/login")) {
        console.log("Still on login page. Please enter your credentials.");
      }

      // Display time remaining
      const timeElapsed = Math.floor((Date.now() - startTime) / 1000);
      const timeRemaining = Math.floor((MAX_WAIT_TIME - (Date.now() - startTime)) / 1000);
      console.log(`Waiting for login to complete... ${timeElapsed}s elapsed, ${timeRemaining}s remaining`);
      
      // Wait before checking again
      await new Promise(resolve => setTimeout(resolve, CHECK_INTERVAL));
      
    } catch (error) {
      // If an error occurs (like context destroyed), just wait and try again
      console.log(`Login check error (this is normal during redirects): ${error.message}`);
      await new Promise(resolve => setTimeout(resolve, 2000));
    }
  }

  console.log("⚠️ Login timeout reached. Please check browser window.");
  return false;
}

/**
 * Setup browser with human-like fingerprint
 */
async function setupBrowser() {
  // Platform-specific user agent
  const userAgents = [
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.114 Safari/537.36',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36 Edg/91.0.864.59',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/14.1.1 Safari/605.1.15'
  ];
  
  // Select a random user agent
  const userAgent = userAgents[Math.floor(Math.random() * userAgents.length)];
  
  // Browser viewport sizes - common sizes
  const viewportSizes = [
    { width: 1366, height: 768 },
    { width: 1440, height: 900 },
    { width: 1920, height: 1080 },
    { width: 1280, height: 720 }
  ];
  
  // Select a random viewport size
  const viewport = viewportSizes[Math.floor(Math.random() * viewportSizes.length)];
  
  // Launch browser
  const browser = await chromium.launch({
    headless: HEADLESS_MODE,
    slowMo: DEBUG_MODE ? 50 : getRandomInt(10, 30),
  });

  // Create a context with the randomly selected user agent and viewport
  const context = await browser.newContext({
    userAgent,
    viewport,
    deviceScaleFactor: Math.random() > 0.5 ? 1 : 2, // Randomize between 1x and 2x scaling
    locale: 'en-US',
    timezoneId: 'America/New_York',
    permissions: ['geolocation'],
    hasTouch: false
  });
  
  // Set realistic geolocation if needed
  await context.setGeolocation({ latitude: 40.730610, longitude: -73.935242 });
  
  return { browser, context };
}

/**
 * Mark a row as having an invalid LinkedIn profile
 */
function markRowAsInvalid(row: CsvRow): void {
  // Preserve the existing LinkedIn URL
  const linkedInUrl = row[LINKEDIN_URL_COLUMN];
  
  // Mark fields as invalid
  row["Role"] = "Invalid LinkedIn link";
  row["Company"] = "Invalid LinkedIn link";
  row["Employment Type"] = "Invalid LinkedIn link";
  row["Start Date"] = "Invalid LinkedIn link";
  row["End Date"] = "Invalid LinkedIn link";
  row["Currently Employed"] = "Invalid LinkedIn link";
}

/**
 * Read the input CSV file
 */
function readCsvFile(filePath: string): Promise<CsvRow[]> {
  return new Promise((resolve, reject) => {
    const fileContent = fs.readFileSync(filePath, "utf8");

    Papa.parse(fileContent, {
      header: true,
      skipEmptyLines: true,
      complete: (results) => {
        resolve(results.data as CsvRow[]);
      },
      error: (error) => {
        reject(error);
      },
    });
  });
}

/**
 * Write data to CSV file - either overwriting or creating a new file
 */
function writeCsvFile(filePath: string, data: CsvRow[], forceOverwrite: boolean = false): boolean {
  try {
    // Ensure all rows have the required columns
    data.forEach(row => {
      // Make sure these columns exist, even if empty
      if (!("Role" in row)) row["Role"] = "";
      if (!("Company" in row)) row["Company"] = "";
      if (!("Employment Type" in row)) row["Employment Type"] = "";
      if (!("Start Date" in row)) row["Start Date"] = "";
      if (!("End Date" in row)) row["End Date"] = "";
      if (!("Currently Employed" in row)) row["Currently Employed"] = "";
    });

    // Generate the CSV content
    const csv = Papa.unparse(data);
    
    // Check if we need to overwrite or if the file doesn't exist yet
    const fileExists = fs.existsSync(filePath);
    if (!fileExists || forceOverwrite) {
      // Write the file
      fs.writeFileSync(filePath, csv);
      if (forceOverwrite && fileExists) {
        console.log(`Overwrote existing file ${filePath}`);
      } else {
        console.log(`Created new file ${filePath}`);
      }
    } else {
      // File exists and we're not forcing an overwrite, so append
      // Since we can't easily append to a CSV, we'll read it first
      console.log(`File ${filePath} already exists, using the same structure...`);
      fs.writeFileSync(filePath, csv);
    }
    
    return true;
  } catch (error) {
    console.error(`Error writing to CSV file ${filePath}:`, error);
    console.log("Will try again later...");
    return false;
  }
}

/**
 * Simulate human-like interaction with a LinkedIn profile
 */
async function humanInteractWithProfile(page: Page): Promise<void> {
  // First, wait a bit as if reading the profile header
  await humanDelay(2000, 5000);
  
  // Scroll down slowly like a human reading the profile
  await humanScroll(page);
  
  // Move mouse randomly over the page
  await randomMouseMovements(page);
  
  // Sometimes click on a section to expand it
  if (Math.random() > 0.7) {
    // Try to find and click on a "Show more" button in experience section
    const showMoreButtons = await page.$$('button:has-text("Show more")');
    if (showMoreButtons.length > 0) {
      const randomButton = showMoreButtons[Math.floor(Math.random() * showMoreButtons.length)];
      await randomButton.click();
      await humanDelay(1000, 3000);
    }
  }
  
  // Final scrolling before extracting data
  await humanScroll(page);
}

/**
 * Navigate to LinkedIn home/feed occasionally to mimic natural browsing
 */
async function visitLinkedInHome(page: Page): Promise<void> {
  console.log("Visiting LinkedIn home feed to appear more natural...");
  
  await page.goto("https://www.linkedin.com/feed/", {
    waitUntil: "domcontentloaded"
  });
  
  // Scroll the feed like a human would
  await humanDelay(3000, 6000);
  await humanScroll(page);
  
  // Sometimes like a post
  if (Math.random() > 0.85) {
    const likeButtons = await page.$$('.react-button__trigger');
    if (likeButtons.length > 0) {
      const randomLike = likeButtons[Math.floor(Math.random() * Math.min(3, likeButtons.length))];
      await randomLike.click();
      await humanDelay(1000, 2000);
    }
  }
  
  await humanDelay(4000, 8000);
}

/**
 * Main function to run the automation
 */
async function main() {
  let browser: Browser | null = null;
  let context = null;
  let loginSuccessful = false;
  let firstWrite = true;  // Track if this is the first write to the output file

  try {
    // Read input CSV
    console.log("Reading input CSV file...");
    const rows = await readCsvFile(INPUT_CSV_PATH);

    console.log(`Found ${rows.length} rows in the CSV.`);

    // Check if LinkedIn URL column exists
    if (rows.length > 0 && !(LINKEDIN_URL_COLUMN in rows[0])) {
      throw new Error(`Column "${LINKEDIN_URL_COLUMN}" not found in the CSV.`);
    }

    // Launch browser with human-like settings
    console.log("Setting up browser...");
    const browserSetup = await setupBrowser();
    browser = browserSetup.browser;
    context = browserSetup.context;

    const page = await context.newPage();

    // Disable automated flags
    await page.addInitScript(() => {
      // Disguise webdriver flags
      Object.defineProperty(navigator, 'webdriver', { get: () => false });
      
      // Disguise automation state
      if (window.navigator.permissions) {
        // @ts-ignore - This is intentionally modifying browser behavior to avoid detection
        const originalQuery = window.navigator.permissions.query;
        // @ts-ignore - Intentionally overriding the permissions API to avoid detection
        window.navigator.permissions.query = (parameters: any) => 
          parameters.name === 'notifications' 
            ? Promise.resolve({ state: Notification.permission }) 
            : originalQuery(parameters);
      }
    });

    // Set a longer default timeout for navigation
    page.setDefaultTimeout(60000);

    // Prompt user to login at the beginning
    console.log("Requesting user login...");
    let loggedIn = false;
    
    try {
      loggedIn = await promptUserForLogin(page);
    } catch (loginError) {
      console.log("Login process encountered an error:", loginError);
      console.log("Please restart the script and try again.");
      return;
    }
    
    if (!loggedIn) {
      console.log("Login process was not completed. Exiting...");
      // Important: Don't return here, let the finally block handle browser closure
      return;
    }
    
    // Mark that login was successful
    loginSuccessful = true;
    console.log("Login successful. Starting to process LinkedIn profiles...");

    // Visit LinkedIn home first as a human would
    await visitLinkedInHome(page);

    // Process each row in batches with natural breaks
    let profilesProcessed = 0;
    const profilesInThisSession = getRandomInt(MIN_PROFILES_PER_SESSION, MAX_PROFILES_PER_SESSION);
    
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      let linkedInUrl = row[LINKEDIN_URL_COLUMN];

      // Skip rows without LinkedIn URLs
      if (!linkedInUrl) {
        console.log(`Row ${i + 2}: No LinkedIn URL found, skipping.`);
        markRowAsInvalid(row);
        continue;
      }

      // Validate and fix LinkedIn URL
      const validUrl = validateAndFixLinkedInUrl(linkedInUrl);
      if (!validUrl) {
        console.log(`Row ${i + 2}: Invalid LinkedIn URL format: ${linkedInUrl}`);
        markRowAsInvalid(row);
        continue;
      }

      // Update with the fixed URL
      linkedInUrl = validUrl;

      try {
        console.log(`Row ${i + 2}: Processing ${linkedInUrl}`);

        // Navigate to the LinkedIn profile with increased timeout
        console.log(`Navigating to ${linkedInUrl}`);
        try {
          await page.goto(linkedInUrl, {
            waitUntil: "domcontentloaded",
            timeout: 45000, // Increase timeout to 45 seconds
          });
        } catch (navigationError) {
          console.error(`Navigation error: ${navigationError}`);
          markRowAsInvalid(row);
          continue;
        }

        // Check if the profile exists with a try/catch block
        try {
          const isValidProfilePage = await isValidProfile(page);
          if (!isValidProfilePage) {
            console.log(`Row ${i + 2}: LinkedIn profile doesn't exist: ${linkedInUrl}`);
            markRowAsInvalid(row);
            continue;
          }
        } catch (profileCheckError) {
          console.error(`Error checking profile validity: ${profileCheckError}`);
          markRowAsInvalid(row);
          continue;
        }

        // Wait for the profile page content to load
        console.log("Waiting for profile content to load...");
        try {
          await page.waitForSelector("body", { timeout: 20000 });
        } catch (selectorError) {
          console.error(`Error waiting for page content: ${selectorError}`);
          markRowAsInvalid(row);
          continue;
        }

        // Simulate human interaction with the profile
        console.log("Viewing profile like a human...");
        await humanInteractWithProfile(page);
        
        // Natural viewing time for the profile
        const viewTime = getRandomInt(PROFILE_VIEW_MIN, PROFILE_VIEW_MAX);
        console.log(`Spending ${Math.round(viewTime/1000)} seconds on this profile...`);
        await new Promise(resolve => setTimeout(resolve, viewTime));

        // Extract the job information with error handling
        console.log("Extracting job information...");
        let jobInfo;
        try {
          jobInfo = await extractJobInfoFromPage(page);
        } catch (extractionError) {
          console.error(`Error extracting job information: ${extractionError}`);
          markRowAsInvalid(row);
          continue;
        }

        if (DEBUG_MODE) {
          console.log(
            "Job information raw result:",
            JSON.stringify(jobInfo, null, 2)
          );
        }

        console.log("Job information extracted:", jobInfo);

        // Update the row with the extracted information - use exact column names for consistency
        row["Role"] = jobInfo.title || "";
        row["Company"] = jobInfo.company || "";
        row["Employment Type"] = jobInfo.employmentType || "";
        row["Start Date"] = jobInfo.startDate || "";
        row["End Date"] = jobInfo.endDate || "";
        row["Currently Employed"] = jobInfo.isCurrentJob ? "Yes" : "No";

        console.log(`Row ${i + 2}: Successfully processed.`);
        
        // Increment profiles processed counter
        profilesProcessed++;
        
        // Write to output CSV immediately after each successful extraction
        console.log("Writing data to output CSV to avoid data loss...");
        const writeSuccess = writeCsvFile(OUTPUT_CSV_PATH, rows, firstWrite);
        
        if (writeSuccess) {
          console.log("✅ Data successfully saved to CSV.");
          if (firstWrite) firstWrite = false;  // Mark that we've done the first write
        }
        
        // Show progress information
        console.log(`Progress: ${i + 1}/${rows.length} profiles processed (${Math.round((i + 1)/rows.length * 100)}% complete)`);
        
        // Take a natural break between sessions
        if (profilesProcessed >= profilesInThisSession && i < rows.length - 1) {
          const breakTime = getRandomInt(SESSION_BREAK_MIN, SESSION_BREAK_MAX);
          const breakMinutes = Math.round(breakTime / 60000);
          
          console.log(`\n=== TAKING A ${breakMinutes} MINUTE BREAK TO AVOID DETECTION ===`);
          console.log(`Processed ${profilesProcessed} profiles in this session`);
          console.log(`Will resume at ${new Date(Date.now() + breakTime).toLocaleTimeString()}`);
          console.log("Do not close the browser, but feel free to use your computer\n");
          
          // Visit LinkedIn feed before break
          await visitLinkedInHome(page);
          
          // Wait for the break duration
          await new Promise(resolve => setTimeout(resolve, breakTime));
          
          // Reset counter and set new session limit
          profilesProcessed = 0;
          const profilesInNextSession = getRandomInt(MIN_PROFILES_PER_SESSION, MAX_PROFILES_PER_SESSION);
          console.log(`\nResuming with the next batch of up to ${profilesInNextSession} profiles\n`);
          
          // Visit LinkedIn feed after break
          await visitLinkedInHome(page);
        } else {
          // Random delay between profiles within the same session
          const delay = getRandomInt(10000, 30000);
          console.log(`Waiting ${Math.round(delay/1000)} seconds before next profile...\n`);
          await new Promise(resolve => setTimeout(resolve, delay));
          
          // Occasionally go back to LinkedIn homepage
          if (Math.random() > 0.7) {
            await visitLinkedInHome(page);
          }
        }
      } catch (error) {
        console.error(`Row ${i + 2}: Error processing profile:`, error);
        markRowAsInvalid(row);
        
        // Write to CSV even after errors to ensure we don't lose progress
        console.log("Writing data to output CSV after error...");
        const writeSuccess = writeCsvFile(OUTPUT_CSV_PATH, rows, firstWrite);
        
        if (writeSuccess) {
          console.log("✅ Error data saved to CSV.");
          if (firstWrite) firstWrite = false;  // Mark that we've done the first write
        }
      }
    }

    // Write the updated data to the output CSV as a final step
    console.log("Writing final results to output CSV...");
    const finalWriteSuccess = writeCsvFile(OUTPUT_CSV_PATH, rows, firstWrite);

    if (finalWriteSuccess) {
      console.log(`Processing complete! Results saved to ${OUTPUT_CSV_PATH}`);
    } else {
      console.log("Failed to write final results. Check the output file manually.");
    }
  } catch (error) {
    console.error("An error occurred:", error);
  } finally {
    // Only close the browser if login was successful
    // This prevents the browser from closing when the user is in the middle of logging in
    if (browser && loginSuccessful) {
      await browser.close();
    } else if (browser) {
      console.log("\n⚠️ Browser will remain open for you to complete the login process manually.");
      console.log("Once you're logged in, please restart the script.\n");
    }
  }
}

main().catch(console.error);
