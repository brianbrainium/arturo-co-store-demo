const pathParts = window.location.pathname.split("/").filter(Boolean);
const storeSlug = pathParts[1] || "";

const storeName = document.querySelector("#storefront-store-name");
const storeUrl = document.querySelector("#storefront-store-url");
const statusBadge = document.querySelector("#storefront-status-badge");
const privacyBadge = document.querySelector("#storefront-privacy-badge");
const description = document.querySelector("#storefront-description");
const onboardingLink = document.querySelector("#storefront-onboarding-link");
const slugLabel = document.querySelector("#storefront-slug");
const ownerLabel = document.querySelector("#storefront-owner");
const siteUrlLabel = document.querySelector("#storefront-site-url");
const statusMessage = document.querySelector("#storefront-status-message");
const productGrid = document.querySelector("#storefront-product-grid");

function setStatusMessage(message, tone = "info") {
  if (!statusMessage) {
    return;
  }

  statusMessage.textContent = message;
  statusMessage.dataset.tone = tone;
}

function formatPrice(value) {
  const amount = Number(value);

  if (Number.isNaN(amount)) {
    return "Custom";
  }

  return new Intl.NumberFormat("en-US", {
    style: "currency",
    currency: "USD",
    maximumFractionDigits: 0,
  }).format(amount);
}

function renderCatalog(products) {
  if (!productGrid) {
    return;
  }

  productGrid.innerHTML = "";

  products.forEach((product) => {
    const card = document.createElement("article");
    card.className = "storefront-product-card";
    card.innerHTML = `
      <div class="storefront-product-art">${String(product.category || "Catalog").slice(0, 2).toUpperCase()}</div>
      <div class="storefront-product-copy">
        <p class="storefront-product-category">${product.category || "Catalog"}</p>
        <h3>${product.name || "Product"}</h3>
        <p>${product.description || "Seeded from the Arturo Co master catalog."}</p>
      </div>
      <strong>${formatPrice(product.price)}</strong>
    `;
    productGrid.appendChild(card);
  });
}

function renderStore(store) {
  if (storeName) {
    storeName.textContent = store.storeName || "Generated Store";
  }

  if (storeUrl) {
    storeUrl.textContent = store.siteUrl || window.location.href;
  }

  if (statusBadge) {
    statusBadge.textContent = (store.status || "unknown").replaceAll("_", " ");
  }

  if (privacyBadge) {
    privacyBadge.textContent = store.store?.isPrivate ? "Private preview" : "Published";
    privacyBadge.dataset.published = String(Boolean(store.store?.published));
  }

  if (description) {
    description.textContent = store.store?.isPrivate
      ? "This draft storefront is private while onboarding is in progress. Publish it from the onboarding flow to simulate launch."
      : "This storefront has been published in the local demo flow and is now visible as a live generated app under the same root.";
  }

  if (onboardingLink) {
    onboardingLink.href = store.onboardingUrl || "/";
  }

  if (slugLabel) {
    slugLabel.textContent = store.siteSlug || storeSlug || "unknown";
  }

  if (ownerLabel) {
    ownerLabel.textContent = store.ownerEmail || "unknown";
  }

  if (siteUrlLabel) {
    siteUrlLabel.textContent = store.siteUrl || window.location.href;
  }

  renderCatalog(Array.isArray(store.catalog) ? store.catalog : []);
}

async function loadStorefront() {
  if (!storeSlug) {
    setStatusMessage("Missing storefront slug in the local URL.", "error");
    return;
  }

  setStatusMessage("Loading generated storefront data...", "info");

  const response = await fetch(`/api/storefronts/${encodeURIComponent(storeSlug)}`);
  const payload = await response.json().catch(() => ({}));

  if (!response.ok) {
    throw new Error(payload.error || "Unable to load storefront.");
  }

  renderStore(payload);
  setStatusMessage("Storefront ready for local testing.", "success");
}

loadStorefront().catch((error) => {
  setStatusMessage(error.message, "error");
});
