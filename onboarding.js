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
