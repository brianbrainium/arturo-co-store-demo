const header = document.querySelector(".site-header");
const menuToggle = document.querySelector(".menu-toggle");
const navLinks = document.querySelectorAll(".site-nav a");
const faqItems = document.querySelectorAll(".faq-item");
const contactForm = document.querySelector("#contact-form");
const contactFormStatus = document.querySelector("#form-status");

const storeModalShell = document.querySelector("#store-modal-shell");
const storeModal = document.querySelector("#create-store-modal");
const storeModalTriggers = document.querySelectorAll("[data-create-store-trigger]");
const storeModalCloseControls = document.querySelectorAll("[data-close-store-modal]");
const storeCreateForm = document.querySelector("#store-create-form");
const storeCreateSubmit = document.querySelector("#store-create-submit");
const storeModalStatus = document.querySelector("#store-modal-status");
const storeModalHint = document.querySelector("#store-modal-hint");

const DEFAULT_MODAL_HINT =
  "A draft WooCommerce store will be provisioned instantly under /stores/{slug}/ and opened in the onboarding wizard.";
const FILE_MODE_HINT =
  "This provisioning flow needs the Arturo Co local server. Run `powershell -ExecutionPolicy Bypass -File .\\server\\Start-ArturoCoServer.ps1` and open http://127.0.0.1:8787.";
const GITHUB_PAGES_HINT =
  "GitHub Pages is running the static demo. Create My Store will open a simulated onboarding flow in this browser instead of calling the live provisioning API.";

if (menuToggle && header) {
  menuToggle.addEventListener("click", () => {
    const isOpen = menuToggle.getAttribute("aria-expanded") === "true";
    menuToggle.setAttribute("aria-expanded", String(!isOpen));
    header.classList.toggle("nav-open", !isOpen);
  });
}

navLinks.forEach((link) => {
  link.addEventListener("click", () => {
    if (!menuToggle || !header) {
      return;
    }

    menuToggle.setAttribute("aria-expanded", "false");
    header.classList.remove("nav-open");
  });
});

faqItems.forEach((item) => {
  item.addEventListener("toggle", () => {
    if (!item.open) {
      return;
    }

    faqItems.forEach((other) => {
      if (other !== item) {
        other.open = false;
      }
    });
  });
});

function isBrowserServedOverHttp() {
  return window.location.protocol === "http:" || window.location.protocol === "https:";
}

function isGitHubPagesMode() {
  return window.location.hostname.endsWith("github.io");
}

function getBasePath() {
  const path = window.location.pathname;

  if (path.endsWith("/")) {
    return path;
  }

  const lastSlashIndex = path.lastIndexOf("/");
  return lastSlashIndex >= 0 ? path.slice(0, lastSlashIndex + 1) : "/";
}

function slugify(value) {
  const normalized = value
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");

  return normalized || "store";
}

function buildDemoOnboardingUrl(email, storeName) {
  const baseUrl = new URL(getBasePath(), window.location.origin);
  const onboardingUrl = new URL("onboarding.html", baseUrl);
  onboardingUrl.searchParams.set("demo", "1");
  onboardingUrl.searchParams.set("email", email);
  onboardingUrl.searchParams.set("storeName", storeName);
  onboardingUrl.searchParams.set("slug", slugify(storeName));
  return onboardingUrl.toString();
}

function setStoreModalStatus(message, tone = "info") {
  if (!storeModalStatus) {
    return;
  }

  storeModalStatus.textContent = message;
  storeModalStatus.dataset.tone = tone;
}

function openStoreModal() {
  if (!storeModalShell || !storeCreateForm) {
    return;
  }

  storeModalShell.hidden = false;
  document.body.classList.add("modal-open");
  storeModalShell.dataset.idempotencyKey = crypto.randomUUID();
  setStoreModalStatus("", "info");

  if (storeModalHint) {
    if (isGitHubPagesMode()) {
      storeModalHint.textContent = GITHUB_PAGES_HINT;
    } else {
      storeModalHint.textContent = isBrowserServedOverHttp()
        ? DEFAULT_MODAL_HINT
        : FILE_MODE_HINT;
    }
  }

  const emailInput = storeCreateForm.querySelector('input[name="email"]');
  if (emailInput) {
    window.setTimeout(() => emailInput.focus(), 40);
  }
}

function closeStoreModal() {
  if (!storeModalShell || !storeCreateForm) {
    return;
  }

  storeModalShell.hidden = true;
  document.body.classList.remove("modal-open");
  delete storeModalShell.dataset.idempotencyKey;
  setStoreModalStatus("", "info");
}

storeModalTriggers.forEach((trigger) => {
  trigger.addEventListener("click", (event) => {
    event.preventDefault();
    openStoreModal();
  });
});

storeModalCloseControls.forEach((control) => {
  control.addEventListener("click", () => closeStoreModal());
});

document.addEventListener("keydown", (event) => {
  if (event.key === "Escape" && storeModalShell && !storeModalShell.hidden) {
    closeStoreModal();
  }
});

if (storeCreateForm && storeCreateSubmit) {
  storeCreateForm.addEventListener("submit", async (event) => {
    event.preventDefault();

    if (!isBrowserServedOverHttp()) {
      setStoreModalStatus(FILE_MODE_HINT, "error");
      return;
    }

    const formData = new FormData(storeCreateForm);
    const email = String(formData.get("email") || "").trim();
    const storeName = String(formData.get("storeName") || "").trim();

    if (!email || !storeName) {
      setStoreModalStatus("Email and store name are required.", "error");
      return;
    }

    const idempotencyKey =
      storeModalShell?.dataset.idempotencyKey || crypto.randomUUID();

    if (storeModalShell) {
      storeModalShell.dataset.idempotencyKey = idempotencyKey;
    }

    storeCreateSubmit.disabled = true;
    setStoreModalStatus("Creating your draft store under the same local root and seeding catalog...", "info");

    try {
      if (isGitHubPagesMode()) {
        setStoreModalStatus(
          "GitHub Pages static demo detected. Opening the simulated onboarding flow...",
          "success"
        );

        window.setTimeout(() => {
          window.location.assign(buildDemoOnboardingUrl(email, storeName));
        }, 500);
        return;
      }

      const response = await fetch("/api/store-drafts", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Idempotency-Key": idempotencyKey,
        },
        body: JSON.stringify({
          email,
          storeName,
        }),
      });

      const payload = await response.json().catch(() => ({}));

      if (!response.ok) {
        const message =
          payload.error ||
          "We could not provision the store right now. Please try again.";
        throw new Error(message);
      }

      setStoreModalStatus(
        `Store created at ${payload.siteUrl}. Redirecting to onboarding...`,
        "success"
      );

      window.setTimeout(() => {
        window.location.assign(payload.onboardingUrl);
      }, 600);
    } catch (error) {
      setStoreModalStatus(error.message, "error");
    } finally {
      storeCreateSubmit.disabled = false;
    }
  });
}

if (contactForm && contactFormStatus) {
  contactForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const name = new FormData(contactForm).get("name");
    contactFormStatus.textContent = `Thanks${name ? `, ${name}` : ""}. Your message has been captured for this demo clone.`;
    contactForm.reset();
  });
}
