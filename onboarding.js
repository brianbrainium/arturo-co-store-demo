const params = new URLSearchParams(window.location.search);
const storeId = params.get("storeId");
const token = params.get("token");

const stepList = document.querySelector("#onboarding-step-list");
const storeName = document.querySelector("#onboarding-store-name");
const storeUrl = document.querySelector("#onboarding-site-url");
const ownerEmail = document.querySelector("#onboarding-owner-email");
const statusLabel = document.querySelector("#onboarding-status");
const currentStepLabel = document.querySelector("#onboarding-current-step");
const statusMessage = document.querySelector("#onboarding-status-message");
const previewLink = document.querySelector("#onboarding-site-link");
const advanceStepButton = document.querySelector("#advance-step-button");
const publishStoreButton = document.querySelector("#publish-store-button");

let storeRecord = null;
const ONBOARDING_STEPS = [
  { id: "confirm-brand", label: "Confirm brand" },
  { id: "customize-theme", label: "Choose colors and logo" },
  { id: "select-catalog", label: "Select catalog" },
  { id: "set-support", label: "Set support details" },
  { id: "review-store", label: "Review store" },
  { id: "publish", label: "Publish store" },
];
const DEMO_CATALOG = [
  {
    name: "Signature Tee",
    category: "Apparel",
    price: 28,
    description: "A seeded Arturo Co t-shirt product for a newly provisioned storefront.",
  },
  {
    name: "Studio Hoodie",
    category: "Apparel",
    price: 54,
    description: "A seeded Arturo Co hoodie product for draft stores.",
  },
  {
    name: "Community Mug",
    category: "Accessories",
    price: 18,
    description: "A seeded Arturo Co accessory product.",
  },
];

function isStaticDemoMode() {
  return params.get("demo") === "1" || window.location.hostname.endsWith("github.io");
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
  const normalized = String(value || "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");

  return normalized || "store";
}

function getDemoStorageKey(slug) {
  return `arturo-co-demo-store:${slug}`;
}

function getDemoStorefrontUrl(slug) {
  const baseUrl = new URL(getBasePath(), window.location.origin);
  const storefrontUrl = new URL("storefront.html", baseUrl);
  storefrontUrl.searchParams.set("demo", "1");
  storefrontUrl.searchParams.set("slug", slug);
  return storefrontUrl.toString();
}

function createDemoStore() {
  const slug = slugify(params.get("slug") || params.get("storeName") || "Arturo Co Demo");
  const storeLabel = params.get("storeName") || "Arturo Co Demo Store";
  const owner = params.get("email") || "demo@arturoco.com";

  return {
    storeId: storeId || `demo-${slug}`,
    storeName: storeLabel,
    siteSlug: slug,
    siteUrl: getDemoStorefrontUrl(slug),
    onboardingUrl: window.location.href,
    status: "ready_private",
    ownerEmail: owner,
    wpSiteId: 1001,
    wpUserId: 2001,
    catalog: DEMO_CATALOG,
    onboarding: {
      currentStep: "confirm-brand",
      completedSteps: [],
      steps: ONBOARDING_STEPS,
    },
    store: {
      published: false,
      isPrivate: true,
    },
  };
}

function readDemoStore() {
  const slug = slugify(params.get("slug") || params.get("storeName") || "Arturo Co Demo");
  const storageKey = getDemoStorageKey(slug);
  const raw = window.localStorage.getItem(storageKey);

  if (!raw) {
    const createdStore = createDemoStore();
    window.localStorage.setItem(storageKey, JSON.stringify(createdStore));
    return createdStore;
  }

  try {
    return JSON.parse(raw);
  } catch (error) {
    const createdStore = createDemoStore();
    window.localStorage.setItem(storageKey, JSON.stringify(createdStore));
    return createdStore;
  }
}

function writeDemoStore(store) {
  window.localStorage.setItem(getDemoStorageKey(store.siteSlug), JSON.stringify(store));
}

function normalizeList(value) {
  if (Array.isArray(value)) {
    return value;
  }

  if (typeof value === "string" && value.length > 0) {
    return [value];
  }

  return [];
}

function setStatusMessage(message, tone = "info") {
  if (!statusMessage) {
    return;
  }

  statusMessage.textContent = message;
  statusMessage.dataset.tone = tone;
}

function getStepIndex(steps, stepId) {
  return steps.findIndex((step) => step.id === stepId);
}

function getNextStep(steps, currentStep) {
  const index = getStepIndex(steps, currentStep);

  if (index === -1 || index === steps.length - 1) {
    return null;
  }

  return steps[index + 1];
}

function renderStore(store) {
  storeRecord = store;

  if (storeName) {
    storeName.textContent = store.storeName;
  }

  if (storeUrl) {
    storeUrl.textContent = store.siteUrl || "Pending";
  }

  if (ownerEmail) {
    ownerEmail.textContent = store.ownerEmail || "Pending";
  }

  if (statusLabel) {
    statusLabel.textContent = store.status;
  }

  if (previewLink) {
    previewLink.href = store.siteUrl || "#";
    previewLink.toggleAttribute("disabled", !store.siteUrl);
  }

  if (!store.onboarding || !stepList) {
    return;
  }

  const completedSteps = new Set(normalizeList(store.onboarding.completedSteps));
  const currentStep = store.onboarding.currentStep;
  const steps = normalizeList(store.onboarding.steps);

  stepList.innerHTML = "";
  steps.forEach((step) => {
    const item = document.createElement("li");
    item.className = "onboarding-step-item";

    if (completedSteps.has(step.id)) {
      item.dataset.state = "complete";
    } else if (step.id === currentStep) {
      item.dataset.state = "current";
    } else {
      item.dataset.state = "pending";
    }

    item.innerHTML = `<strong>${step.label}</strong><span>${step.id}</span>`;
    stepList.appendChild(item);
  });

  const activeStep = steps.find((step) => step.id === currentStep);
  if (currentStepLabel) {
    currentStepLabel.textContent = activeStep
      ? `${activeStep.label} is next.`
      : "All onboarding steps are complete.";
  }

  if (advanceStepButton) {
    const canAdvance = store.status !== "published" && Boolean(getNextStep(steps, currentStep));
    advanceStepButton.disabled = !canAdvance;
  }

  if (publishStoreButton) {
    publishStoreButton.disabled = store.status === "published";
  }
}

async function fetchStore() {
  if (isStaticDemoMode()) {
    renderStore(readDemoStore());
    setStatusMessage("GitHub Pages static demo mode. Progress is stored in this browser.", "success");
    return;
  }

  if (!storeId || !token) {
    setStatusMessage("Missing onboarding token or store ID.", "error");
    return;
  }

  const response = await fetch(`/api/store-drafts/${storeId}?token=${encodeURIComponent(token)}`);
  const payload = await response.json();

  if (!response.ok) {
    throw new Error(payload.error || "Failed to load store.");
  }

  renderStore(payload);
}

async function postJson(url, body) {
  const response = await fetch(url, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
  });

  const payload = await response.json();

  if (!response.ok) {
    throw new Error(payload.error || "Request failed.");
  }

  return payload;
}

if (advanceStepButton) {
  advanceStepButton.addEventListener("click", async () => {
    if (!storeRecord?.onboarding) {
      return;
    }

    const currentStep = storeRecord.onboarding.currentStep;
    const steps = normalizeList(storeRecord.onboarding.steps);
    const nextStep = getNextStep(steps, currentStep);

    if (!nextStep) {
      setStatusMessage("All steps are complete. You can publish the store now.", "success");
      return;
    }

    advanceStepButton.disabled = true;
    setStatusMessage(`Saving ${currentStep} and moving to ${nextStep.label}...`, "info");

    try {
      if (isStaticDemoMode()) {
        const completedSteps = new Set(normalizeList(storeRecord.onboarding.completedSteps));
        completedSteps.add(currentStep);

        storeRecord.onboarding.completedSteps = Array.from(completedSteps);
        storeRecord.onboarding.currentStep = nextStep.id;
        storeRecord.status =
          storeRecord.status === "ready_private" ? "onboarding_in_progress" : storeRecord.status;

        writeDemoStore(storeRecord);
        renderStore(storeRecord);
        setStatusMessage(`Marked ${currentStep} complete in the static demo.`, "success");
        return;
      }

      const payload = await postJson(`/api/store-drafts/${storeId}/onboarding-progress`, {
        token,
        completedStep: currentStep,
        currentStep: nextStep.id,
      });

      renderStore(payload);
      setStatusMessage(`Marked ${currentStep} complete.`, "success");
    } catch (error) {
      setStatusMessage(error.message, "error");
    } finally {
      advanceStepButton.disabled = false;
    }
  });
}

if (publishStoreButton) {
  publishStoreButton.addEventListener("click", async () => {
    publishStoreButton.disabled = true;
    setStatusMessage("Publishing your storefront and removing the privacy gate...", "info");

    try {
      if (isStaticDemoMode()) {
        const completedSteps = new Set(normalizeList(storeRecord.onboarding.completedSteps));
        completedSteps.add("publish");

        storeRecord.status = "published";
        storeRecord.store.published = true;
        storeRecord.store.isPrivate = false;
        storeRecord.onboarding.completedSteps = Array.from(completedSteps);
        storeRecord.onboarding.currentStep = "publish";

        writeDemoStore(storeRecord);
        renderStore(storeRecord);
        setStatusMessage("Store published successfully in the static demo.", "success");
        return;
      }

      const payload = await postJson(`/api/store-drafts/${storeId}/publish`, {
        token,
      });

      renderStore(payload);
      setStatusMessage("Store published successfully.", "success");
    } catch (error) {
      setStatusMessage(error.message, "error");
      publishStoreButton.disabled = false;
    }
  });
}

fetchStore().catch((error) => {
  setStatusMessage(error.message, "error");
});
