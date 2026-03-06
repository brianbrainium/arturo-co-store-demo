const params = new URLSearchParams(window.location.search);
const storeSlug =
  params.get("slug") ||
  ((window.location.pathname.match(/\/stores\/([^/]+)\/?$/) || [])[1] ?? "");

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

  if (/\/stores\/[^/]+\/?$/.test(path)) {
    return path.replace(/\/stores\/[^/]+\/?$/, "/");
  }

  if (path.endsWith("/")) {
    return path;
  }

  const lastSlashIndex = path.lastIndexOf("/");
  return lastSlashIndex >= 0 ? path.slice(0, lastSlashIndex + 1) : "/";
}

function getDemoStorageKey(slug) {
  return `arturo-co-demo-store:${slug}`;
}

function readDemoStore() {
  if (!storeSlug) {
    return null;
  }

  const raw = window.localStorage.getItem(getDemoStorageKey(storeSlug));

  if (raw) {
    try {
      return JSON.parse(raw);
    } catch (error) {
      window.localStorage.removeItem(getDemoStorageKey(storeSlug));
    }
  }

  const baseUrl = new URL(getBasePath(), window.location.origin);
  const onboardingUrl = new URL("onboarding.html", baseUrl);
  onboardingUrl.searchParams.set("demo", "1");
  onboardingUrl.searchParams.set("slug", storeSlug);

  return {
    storeName: params.get("storeName") || "Arturo Co Demo Store",
    siteSlug: storeSlug,
    siteUrl: window.location.href,
    onboardingUrl: onboardingUrl.toString(),
    status: "ready_private",
    ownerEmail: params.get("email") || "demo@arturoco.com",
    catalog: DEMO_CATALOG,
    store: {
      isPrivate: true,
      published: false,
    },
  };
}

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

  if (isStaticDemoMode()) {
    const demoStore = readDemoStore();

    if (!demoStore) {
      setStatusMessage("Unable to load the static storefront demo.", "error");
      return;
    }

    renderStore(demoStore);
    setStatusMessage("GitHub Pages static storefront demo ready.", "success");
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
