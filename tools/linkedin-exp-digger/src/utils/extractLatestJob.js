/**
 * True Final LinkedIn Job Extractor
 *
 * Extracts the latest job information from any LinkedIn profile, handling:
 * - Single role profiles
 * - Multi-role company profiles (correctly identifying parent company)
 * - Various LinkedIn layouts and formats
 * - Company names in different formats (text, links, URLs)
 * - Different date formats (including year-only dates)
 * - Edge cases for year-only date ranges
 * - Preserves full legal company names including suffixes
 *
 * Returns the job title, company, dates, employment type, and current status
 */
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
    // STEP 1: Find the Experience section header
    const experienceSectionHeaders = Array.from(
      document.querySelectorAll("h2, h3")
    ).filter((el) => el.textContent.trim().includes("Experience"));

    if (experienceSectionHeaders.length === 0) {
      console.log("Experience section not found");
      return result;
    }

    const experienceHeader = experienceSectionHeaders[0];

    // STEP 2: Find the experience section container
    const experienceSection = findExperienceSection(experienceHeader);
    if (!experienceSection) {
      console.log("Experience section container not found");
      return result;
    }

    // STEP 3: Find the first job container (could be a company with multiple roles or a single job)
    const firstJobContainer = findFirstJobContainer(experienceSection);
    if (!firstJobContainer) {
      console.log("First job container not found");
      return result;
    }

    // STEP 4: Determine if this is a multi-role company or a single job
    const isMultiRoleCompany = isCompanyWithMultipleRoles(firstJobContainer);

    if (isMultiRoleCompany) {
      // This is a company with multiple roles
      const companyInfo = extractCompanyInfoFromParent(firstJobContainer);
      const latestRole = findLatestRole(firstJobContainer);

      if (latestRole && companyInfo.companyName) {
        const roleInfo = extractRoleInfo(latestRole);

        result.title = roleInfo.title;
        result.company = companyInfo.companyName;
        result.startDate = roleInfo.startDate;
        result.endDate = roleInfo.endDate;
        result.isCurrentJob = roleInfo.isCurrentJob;
        result.employmentType =
          companyInfo.employmentType || roleInfo.employmentType;
      }
    } else {
      // This is a standalone job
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

/**
 * Find the experience section container based on the header
 */
function findExperienceSection(header) {
  // Navigate up to find the section container
  let current = header;
  let depth = 0;
  const maxDepth = 5;

  while (current && depth < maxDepth) {
    // Look for the sibling list or container that holds job entries
    const nextElement = current.nextElementSibling;
    if (
      nextElement &&
      (nextElement.querySelector("li") ||
        nextElement.querySelector(
          '[data-view-name="profile-component-entity"]'
        ) ||
        nextElement.querySelector(".pvs-entity__sub-components"))
    ) {
      return nextElement;
    }

    // Try parent elements
    current = current.parentElement;

    // If at a section level, check its children for job entries
    if (current && current.tagName === "SECTION") {
      const jobContainer = current.querySelector(
        ".LvcrtUiKBIbuKiccNYUxhMWWfaHNGRrygnC, ul, .pvs-list, .pvs-entity__sub-components"
      );
      if (
        jobContainer &&
        (jobContainer.querySelector("li") ||
          jobContainer.querySelector(
            '[data-view-name="profile-component-entity"]'
          ))
      ) {
        return jobContainer;
      }
    }

    depth++;
  }

  // Last resort: find any section with job entries
  const allSections = document.querySelectorAll('section, [role="main"] > div');
  for (const section of allSections) {
    if (
      section.compareDocumentPosition(header) & Node.DOCUMENT_POSITION_PRECEDING
    ) {
      const jobEntries = section.querySelectorAll(
        'li, [data-view-name="profile-component-entity"]'
      );
      if (jobEntries.length > 0) {
        return section;
      }
    }
  }

  return null;
}

/**
 * Find the latest job container (prioritizing current jobs) in the experience section
 */
function findFirstJobContainer(experienceSection) {
  // First look for list items or entity containers
  const jobItems = experienceSection.querySelectorAll(
    'li.artdeco-list__item, [data-view-name="profile-component-entity"]'
  );
  if (jobItems.length > 0) {
    // First priority: Return the first item with "Present" status
    for (const item of jobItems) {
      if (item.textContent.includes("Present")) {
        return item;
      }
    }

    // Second priority: Return the first item with date information
    for (const item of jobItems) {
      if (item.textContent.includes("202")) {
        // Has recent year
        return item;
      }
    }

    // If no items with dates, return the first item
    return jobItems[0];
  }
  return null;
}

/**
 * Determine if a container is a company with multiple roles
 */
function isCompanyWithMultipleRoles(container) {
  // Check if there are nested roles within this container
  const nestedRoles = container.querySelectorAll(
    '.pvs-entity__sub-components [data-view-name="profile-component-entity"]'
  );

  // If there are nested roles and at least one has a date, this is a multi-role company
  if (nestedRoles.length > 0) {
    for (const role of nestedRoles) {
      if (role.textContent.match(/\d{4}/)) {
        return true;
      }
    }
  }

  return false;
}

/**
 * Extract company information from a parent container in multi-role profiles
 */
function extractCompanyInfoFromParent(container) {
  const result = {
    companyName: null,
    employmentType: null,
  };

  // First, look for the company name in the bold text outside of nested components
  const boldElements = Array.from(container.querySelectorAll(".t-bold")).filter(
    (el) => !el.closest(".pvs-entity__sub-components")
  );

  if (boldElements.length > 0) {
    const companyNameText = boldElements[0].textContent.trim();
    result.companyName = cleanCompanyName(companyNameText);
  }

  // If no company name found, try other methods
  if (!result.companyName) {
    // Try to get company name from the logo alt text
    const logoImgs = container.querySelectorAll('img[alt*="logo"]');
    for (const img of logoImgs) {
      const altText = img.getAttribute("alt");
      if (altText && altText.includes("logo")) {
        result.companyName = cleanCompanyName(altText.replace(/\s+logo$/i, ""));
        break;
      }
    }
  }

  // If still no company name, try from company links
  if (!result.companyName) {
    const companyLinks = container.querySelectorAll('a[href*="/company/"]');
    if (companyLinks.length > 0) {
      const link = companyLinks[0];
      const normalTextElements = link.querySelectorAll(
        ".t-14.t-normal:not(.t-black--light)"
      );

      if (normalTextElements.length > 0) {
        const text = normalTextElements[0].textContent.trim();
        result.companyName = cleanCompanyName(text);
      }
    }
  }

  // Look for employment type in the normal text outside of nested components
  const normalTextElements = Array.from(
    container.querySelectorAll(".t-14.t-normal:not(.t-black--light)")
  ).filter((el) => !el.closest(".pvs-entity__sub-components"));

  for (const el of normalTextElements) {
    const text = el.textContent.trim();

    if (text) {
      // Format: Text might be "Company Name" or "Employment Type · Duration"
      if (text.includes("·")) {
        const parts = text.split("·").map((p) => p.trim());

        if (!result.companyName && parts[0]) {
          result.companyName = cleanCompanyName(parts[0]);
        }

        // Check if second part contains employment type
        if (parts.length > 1 && isEmploymentType(parts[1])) {
          result.employmentType = getEmploymentType(parts[1]);
        } else if (parts.length > 0 && isEmploymentType(parts[0])) {
          // Sometimes the employment type is in the first part
          result.employmentType = getEmploymentType(parts[0]);
        }
      } else if (isEmploymentType(text)) {
        // Just an employment type
        result.employmentType = getEmploymentType(text);
      } else if (!result.companyName) {
        // Might be just a company name
        result.companyName = cleanCompanyName(text);
      }
    }
  }

  return result;
}

/**
 * Find the latest role from a company with multiple roles
 */
function findLatestRole(container) {
  // Get all role elements
  const roles = container.querySelectorAll(
    '.pvs-entity__sub-components [data-view-name="profile-component-entity"]'
  );
  if (roles.length === 0) return null;

  // Extract date info for each role
  const rolesWithDates = Array.from(roles).map((role) => {
    const dateInfo = extractDateInfo(role);
    return {
      element: role,
      ...dateInfo,
    };
  });

  // First prioritize current roles (with "Present" end date)
  const currentRoles = rolesWithDates.filter((role) => role.isCurrentJob);

  if (currentRoles.length > 0) {
    // Return the most recent current role
    return currentRoles[0].element;
  }

  // If no current roles, sort by end date (most recent first)
  rolesWithDates.sort((a, b) => {
    const dateA =
      parseDateForSorting(a.endDate) || parseDateForSorting(a.startDate);
    const dateB =
      parseDateForSorting(b.endDate) || parseDateForSorting(b.startDate);

    if (!dateA && !dateB) return 0;
    if (!dateA) return 1;
    if (!dateB) return -1;

    return dateB - dateA; // Most recent first
  });

  return rolesWithDates[0].element;
}

/**
 * Extract role information from a role element
 */
function extractRoleInfo(roleElement) {
  const result = {
    title: null,
    startDate: null,
    endDate: null,
    isCurrentJob: false,
    employmentType: null,
  };

  // Extract title from the bold text
  const titleElements = roleElement.querySelectorAll(
    '.t-bold, [class*="title"], .mr1.hoverable-link-text'
  );
  for (const el of titleElements) {
    const text = el.textContent.trim();
    if (!text || text.includes("Show all") || text.includes("About Us"))
      continue;

    result.title = cleanText(text);
    break;
  }

  // Extract date information
  const dateInfo = extractDateInfo(roleElement);
  result.startDate = dateInfo.startDate;
  result.endDate = dateInfo.endDate;
  result.isCurrentJob = dateInfo.isCurrentJob;

  // Extract employment type
  const normalTextElements = roleElement.querySelectorAll(
    ".t-14.t-normal:not(.t-black--light)"
  );
  for (const el of normalTextElements) {
    const text = el.textContent.trim();
    if (!text) continue;

    if (text.includes("·")) {
      const parts = text.split("·").map((p) => p.trim());
      if (parts.length > 1 && isEmploymentType(parts[1])) {
        result.employmentType = getEmploymentType(parts[1]);
        break;
      }
    } else if (isEmploymentType(text)) {
      result.employmentType = getEmploymentType(text);
      break;
    }
  }

  return result;
}

/**
 * Extract job information from a standalone job element (not a company with multiple roles)
 */
function extractJobInfo(jobElement) {
  const result = {
    title: null,
    company: null,
    startDate: null,
    endDate: null,
    isCurrentJob: false,
    employmentType: null,
  };

  // STEP 1: Extract title - usually the first bold element
  const boldElements = jobElement.querySelectorAll(".t-bold");
  if (boldElements.length >= 1) {
    // Skip elements that are clearly not job titles (like "About Us")
    for (const el of boldElements) {
      const text = el.textContent.trim();
      if (text && !text.includes("About Us") && !text.includes("Show all")) {
        result.title = cleanText(text);
        break;
      }
    }
  }

  // STEP 2: Extract company name from normal text elements
  const normalTextElements = jobElement.querySelectorAll(
    ".t-14.t-normal:not(.t-black--light)"
  );
  for (const el of normalTextElements) {
    const text = el.textContent.trim();
    if (!text) continue;

    // Skip if element is in a sub-component
    if (el.closest(".pvs-entity__sub-components")) continue;

    // Handle formats: "Company · Employment Type" or just "Company"
    if (text.includes("·")) {
      const parts = text.split("·").map((p) => p.trim());

      // First part is usually the company name
      if (parts[0] && !isEmploymentType(parts[0])) {
        result.company = cleanCompanyName(parts[0]);
      }

      // Second part might be employment type
      if (parts.length > 1 && isEmploymentType(parts[1])) {
        result.employmentType = getEmploymentType(parts[1]);
      }
    } else if (!isEmploymentType(text)) {
      // Just a company name (not employment type)
      result.company = cleanCompanyName(text);
    } else if (isEmploymentType(text)) {
      // Just an employment type without company
      result.employmentType = getEmploymentType(text);
    }

    // Once we've found company and employment type, we can break
    if (result.company && result.employmentType) break;
  }

  // If no company name found yet, try other methods
  if (!result.company) {
    // Try to get from logo alt text
    const logoImgs = jobElement.querySelectorAll('img[alt*="logo"]');
    for (const img of logoImgs) {
      const altText = img.getAttribute("alt");
      if (altText && altText.includes("logo")) {
        result.company = cleanCompanyName(altText.replace(/\s+logo$/i, ""));
        break;
      }
    }

    // If still no company name, try from company links
    if (!result.company) {
      const companyLinks = jobElement.querySelectorAll('a[href*="/company/"]');
      if (companyLinks.length > 0) {
        // Extract from URL keywords for universities
        const href = companyLinks[0].getAttribute("href");
        if (href && href.includes("keywords=")) {
          const keywordsMatch = href.match(/keywords=([^&]+)/);
          if (keywordsMatch) {
            result.company = cleanCompanyName(
              decodeURIComponent(keywordsMatch[1].replace(/\+/g, " "))
            );
          }
        }
      }
    }
  }

  // STEP 3: Extract date information
  const dateInfo = extractDateInfo(jobElement);
  result.startDate = dateInfo.startDate;
  result.endDate = dateInfo.endDate;
  result.isCurrentJob = dateInfo.isCurrentJob;

  return result;
}

/**
 * Extract date information from an element
 */
function extractDateInfo(element) {
  const result = {
    startDate: null,
    endDate: null,
    isCurrentJob: false,
  };

  // Look for date elements
  const dateElements = element.querySelectorAll(
    '.t-black--light, [class*="caption"]'
  );
  for (const el of dateElements) {
    const text = el.textContent.trim();
    if (!text || !text.match(/\d{4}/)) continue;

    // Check if this is a current job (contains "Present")
    if (text.includes("Present")) {
      result.isCurrentJob = true;
      result.endDate = "Present";

      // Extract start date - look for either month+year or just year
      const startDateMatch = text.match(
        /([A-Za-z]+\s+\d{4}|(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{4}|(?:0?[1-9]|1[0-2])\/\d{4})/i
      );
      if (startDateMatch) {
        result.startDate = startDateMatch[0].trim();
      } else {
        // Check for just a year as start date
        const yearMatch = text.match(/^(\d{4})\s*[-–]/);
        if (yearMatch) {
          result.startDate = yearMatch[1].trim();
        }
      }
    } else {
      // Case: "2022 - 2022" format (year to year)
      const yearToYearMatch = text.match(/(\d{4})\s*[-–]\s*(\d{4})/);
      if (yearToYearMatch) {
        result.startDate = yearToYearMatch[1].trim();
        result.endDate = yearToYearMatch[2].trim();
        return result;
      }

      // Case: "2022 to 2022" format
      const yearToYearTextMatch = text.match(/(\d{4})\s+to\s+(\d{4})/i);
      if (yearToYearTextMatch) {
        result.startDate = yearToYearTextMatch[1].trim();
        result.endDate = yearToYearTextMatch[2].trim();
        return result;
      }

      // Try to match a full date range with month+year format
      const fullDateRangeMatch = text.match(
        /([A-Za-z]+\s+\d{4}|(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{4}|(?:0?[1-9]|1[0-2])\/\d{4})\s*[-–]\s*([A-Za-z]+\s+\d{4}|(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{4}|(?:0?[1-9]|1[0-2])\/\d{4})/i
      );

      if (fullDateRangeMatch) {
        result.startDate = fullDateRangeMatch[1].trim();
        result.endDate = fullDateRangeMatch[2].trim();
      } else {
        // Try to match a date range where the start date is just a year
        const yearStartDateRangeMatch = text.match(
          /(\d{4})\s*[-–]\s*([A-Za-z]+\s+\d{4}|(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{4})/i
        );

        if (yearStartDateRangeMatch) {
          result.startDate = yearStartDateRangeMatch[1].trim();
          result.endDate = yearStartDateRangeMatch[2].trim();
        } else {
          // Just try to extract any years as a fallback
          const years = text.match(/\d{4}/g);
          if (years && years.length >= 2) {
            result.startDate = years[0];
            result.endDate = years[1];
          } else if (years && years.length === 1) {
            // Just a single year, assume it's the start date
            result.startDate = years[0];
          }
        }
      }
    }

    break;
  }

  return result;
}

/**
 * Clean a company name by removing common issues
 * FIXED: No longer strips important company suffixes like "LIMITED"
 */
function cleanCompanyName(text) {
  if (!text) return text;

  // Remove any "About Us" text
  text = text.replace(/About\s+Us\s+/i, "");

  // Remove "Thumbnail for" text that sometimes appears
  text = text.replace(/Thumbnail\s+for\s+/i, "");

  // IMPORTANT: We've removed the regex that strips suffixes like "Limited"
  // This ensures we preserve the full legal company name

  // Remove trailing/leading punctuation or whitespace
  text = text.replace(/^[\s\.,;:]+|[\s\.,;:]+$/g, "");

  // Remove duplicate text
  return cleanText(text);
}

/**
 * Clean text by removing duplicates and trimming
 */
function cleanText(text) {
  if (!text) return text;
  text = text.trim();

  // Check for exact duplicates (e.g., "TextText")
  const halfLength = Math.floor(text.length / 2);
  if (halfLength > 0) {
    const firstHalf = text.substring(0, halfLength);
    const secondHalf = text.substring(halfLength, text.length);

    if (firstHalf === secondHalf) {
      return firstHalf;
    }
  }

  // Check for word-level duplicates
  const words = text.split(" ");
  const wordCount = words.length;

  if (wordCount >= 2 && wordCount % 2 === 0) {
    const midpoint = wordCount / 2;
    const firstHalfWords = words.slice(0, midpoint).join(" ");
    const secondHalfWords = words.slice(midpoint).join(" ");

    if (firstHalfWords === secondHalfWords) {
      return firstHalfWords;
    }
  }

  return text;
}

/**
 * Parse a date string into a date object for sorting
 */
function parseDateForSorting(dateStr) {
  if (!dateStr) return null;
  if (dateStr === "Present") return new Date(); // Present = current date

  try {
    const monthMap = {
      jan: 0,
      feb: 1,
      mar: 2,
      apr: 3,
      may: 4,
      jun: 5,
      jul: 6,
      aug: 7,
      sep: 8,
      oct: 9,
      nov: 10,
      dec: 11,
      january: 0,
      february: 1,
      march: 2,
      april: 3,
      june: 5,
      july: 6,
      august: 7,
      september: 8,
      october: 9,
      november: 10,
      december: 11,
    };

    // Format: "Month Year" (e.g., "Jan 2021")
    const monthYearMatch = dateStr.match(/([a-z]+)\s+(\d{4})/i);
    if (monthYearMatch) {
      const month = monthMap[monthYearMatch[1].toLowerCase()];
      const year = parseInt(monthYearMatch[2]);

      if (month !== undefined && !isNaN(year)) {
        return new Date(year, month, 1);
      }
    }

    // Format: "MM/YYYY" (e.g., "01/2021")
    const mmYYYYMatch = dateStr.match(/(\d{1,2})\/(\d{4})/);
    if (mmYYYYMatch) {
      const month = parseInt(mmYYYYMatch[1]) - 1;
      const year = parseInt(mmYYYYMatch[2]);

      if (!isNaN(month) && !isNaN(year)) {
        return new Date(year, month, 1);
      }
    }

    // Format: Just a year (e.g., "2021")
    if (/^\d{4}$/.test(dateStr)) {
      return new Date(parseInt(dateStr), 0, 1); // January 1st of that year
    }

    // Last resort: extract any year
    const yearMatch = dateStr.match(/\d{4}/);
    if (yearMatch) {
      return new Date(parseInt(yearMatch[0]), 0, 1);
    }
  } catch (e) {
    console.error("Error parsing date:", e);
  }

  return null;
}

/**
 * Check if text is likely an employment type
 */
function isEmploymentType(text) {
  const employmentTypes = [
    "full-time",
    "part-time",
    "self-employed",
    "freelance",
    "contract",
    "internship",
    "apprenticeship",
    "temporary",
    "volunteer",
    "seasonal",
  ];

  const lowerText = text.toLowerCase();
  return employmentTypes.some((type) => lowerText.includes(type));
}

/**
 * Extract just the employment type from text
 */
function getEmploymentType(text) {
  const employmentTypes = {
    "full-time": "Full-time",
    "part-time": "Part-time",
    "self-employed": "Self-employed",
    freelance: "Freelance",
    contract: "Contract",
    internship: "Internship",
    apprenticeship: "Apprenticeship",
    temporary: "Temporary",
    volunteer: "Volunteer",
    seasonal: "Seasonal",
  };

  const lowerText = text.toLowerCase();

  for (const [key, value] of Object.entries(employmentTypes)) {
    if (lowerText.includes(key)) {
      return value;
    }
  }

  return null; // Return null if no employment type found
}

/**
 * Check if a string is just a numeric ID
 */
function isNumericString(str) {
  return /^\d+$/.test(str);
}

// Execute the function and display the results
const jobInfo = extractLatestJob();

// Format and display the results in console
console.log(
  "%c LinkedIn Job Information ",
  "background: #0077B5; color: white; font-size: 16px; font-weight: bold; padding: 4px 8px; border-radius: 4px;"
);
console.log(
  `%c Role: %c ${jobInfo.title || "Not found"}`,
  "font-weight: bold;",
  "font-weight: normal;"
);
console.log(
  `%c Company: %c ${jobInfo.company || "Not found"}`,
  "font-weight: bold;",
  "font-weight: normal;"
);
console.log(
  `%c Employment Type: %c ${jobInfo.employmentType || "Not specified"}`,
  "font-weight: bold;",
  "font-weight: normal;"
);
console.log(
  `%c Start Date: %c ${jobInfo.startDate || "Not found"}`,
  "font-weight: bold;",
  "font-weight: normal;"
);
console.log(
  `%c End Date: %c ${jobInfo.endDate || "Not found"}`,
  "font-weight: bold;",
  "font-weight: normal;"
);
console.log(
  `%c Currently Employed: %c ${jobInfo.isCurrentJob ? "Yes" : "No"}`,
  "font-weight: bold;",
  "font-weight: normal;"
);

// Return the results for further use
jobInfo;
