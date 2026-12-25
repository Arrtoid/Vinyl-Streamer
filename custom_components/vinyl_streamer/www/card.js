// SPDX-FileCopyrightText: 2026 Arrtoid
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Dashboard card for Vinyl Streamer. It finds the sensors by itself.

const hexagon = (cx, cy, r) =>
  "M" + [0, 1, 2, 3, 4, 5]
    .map((k) => [cx + r * Math.sin((Math.PI * k) / 3), cy - r * Math.cos((Math.PI * k) / 3)])
    .map(([x, y]) => `${x.toFixed(1)} ${y.toFixed(1)}`)
    .join("L") + "Z";

let honeycomb = "";
for (let row = 0; row < 7; row++)
  for (let col = 0; col < 5; col++)
    honeycomb += hexagon(330 + col * 42 + (row % 2) * 21, -4 + row * 36, 20);

const grooves = [80, 73, 66, 59, 52, 45].map((r) => `<circle r="${r}"/>`).join("");
const bars = [[16, 0.2], [24, 0.7], [13, 0.45], [20, 1.1]]
  .map(([h, delay], i) =>
    `<rect x="${i * 9}" y="${-h}" width="5" height="${h}" rx="2" style="animation-delay:-${delay}s"/>`)
  .join("");

const TEMPLATE = `
<style>
  ha-card { position: relative; overflow: hidden; container-type: inline-size; cursor: pointer; }
  svg { display: block; width: 100%; font-family: Roboto, system-ui, sans-serif; font-weight: 500; }
  .record { animation: spin 1.8s linear infinite paused; }
  .bars { display: none; fill: #b794f6; }
  .bars rect { animation: bar .9s ease-in-out infinite alternate; }
  .arm { transform: rotate(-8deg); transition: transform 1s; }
  .playing .record { animation-play-state: running; }
  .playing .bars { display: inline; }
  .playing .arm { transform: rotate(12deg); }
  .row { position: absolute; left: 49.6%; display: flex; align-items: center; gap: 8px;
    transform: translateY(-50%); color: #e9e2f7; white-space: nowrap;
    font-size: clamp(7px, 3.1cqw, 16px); }
  .row ha-icon { color: #b794f6; --mdc-icon-size: 20px; }
  @keyframes spin { to { transform: rotate(360deg); } }
  @keyframes bar { from { transform: scaleY(.25); } }
  @media (prefers-reduced-motion: reduce) { .record, .bars rect { animation: none; } }
</style>
<ha-card>
  <svg viewBox="0 0 500 220">
    <defs>
      <linearGradient id="back" x2="1" y2="1">
        <stop stop-color="#2a2140"/><stop offset="1" stop-color="#15111d"/>
      </linearGradient>
      <linearGradient id="fade">
        <stop offset=".6" stop-color="#fff" stop-opacity="0"/><stop offset="1" stop-color="#fff"/>
      </linearGradient>
      <mask id="mask"><path fill="url(#fade)" d="M0 0h500v220H0z"/></mask>
    </defs>
    <path fill="url(#back)" d="M0 0h500v220H0z"/>
    <path mask="url(#mask)" fill="none" stroke="#8a63d2" stroke-width="2" opacity=".5" d="${honeycomb}"/>
    <text x="248" y="50" font-size="12" letter-spacing="2" fill="#b794f6">TURNTABLE</text>
    <text class="state" x="248" y="92" font-size="32"></text>
    <g transform="translate(400 93)"><g class="bars">${bars}</g></g>
    <g transform="translate(112 110)">
      <circle r="96" fill="#0d0a12"/>
      <circle r="95" fill="none" stroke="#8a63d2" stroke-opacity=".45"/>
      <circle r="88" fill="#17141c"/>
      <g fill="none" stroke="#3b3546">${grooves}</g>
      <g class="record">
        <path d="${hexagon(0, 0, 32)}" fill="#b794f6" stroke="#b794f6" stroke-width="6" stroke-linejoin="round"/>
        <path d="M-14 -20h28M-9 -9h18" stroke="#4b2f86" stroke-width="3" stroke-linecap="round"/>
      </g>
      <path d="M0 0L-80 -37A88 88 0 0 1 -51 -72ZM0 0L80 37A88 88 0 0 1 51 72Z" fill="#fff" opacity=".09"/>
      <circle r="5" fill="#17141c"/>
    </g>
    <g transform="translate(224 39)">
      <g class="arm" fill="none" stroke-linecap="round" stroke-linejoin="round">
        <path d="M0 0V84L-22 118" stroke="#17141c" stroke-width="11"/>
        <path d="M0 0V84L-22 118" stroke="#f6f1ff" stroke-width="6"/>
        <path d="M-19 113L-27 126" stroke="#17141c" stroke-width="17"/>
        <path d="M-19 113L-27 126" stroke="#f6f1ff" stroke-width="12"/>
      </g>
      <circle r="14" fill="#f6f1ff" stroke="#17141c" stroke-width="3"/>
      <circle r="5" fill="#17141c"/>
    </g>
  </svg>
  <div class="row" data-key="sound_card" style="top:62%"><ha-icon></ha-icon><span></span></div>
  <div class="row" data-key="listeners" style="top:78%"><ha-icon icon="mdi:headphones"></ha-icon><span></span></div>
</ha-card>`;

class VinylStreamerCard extends HTMLElement {
  setConfig() {
    if (this.shadowRoot) return;
    this.attachShadow({ mode: "open" }).innerHTML = TEMPLATE;
    this.card = this.shadowRoot.querySelector("ha-card");
    this.card.addEventListener("click", (event) => {
      const entityId = this.ids?.[event.target.closest(".row")?.dataset.key ?? "playing"];
      if (entityId)
        this.dispatchEvent(new CustomEvent("hass-more-info",
          { detail: { entityId }, bubbles: true, composed: true }));
    });
  }

  set hass(hass) {
    // Look the sensors up in the registry, so they can have any name.
    if (this.registry !== hass.entities) {
      this.registry = hass.entities;
      this.ids = {};
      for (const entity of Object.values(hass.entities))
        if (entity.platform === "vinyl_streamer") this.ids[entity.translation_key] ??= entity.entity_id;
    }
    const playing = hass.states[this.ids.playing]?.state;
    const soundCard = hass.states[this.ids.sound_card];
    const [text, color] =
      playing === "on" ? ["Playing", "#fff"]
      : playing !== "off" ? ["No connection", "#a79fb8"]
      : soundCard?.state === "off" ? ["No sound card", "#ffb86b"]
      : ["Ready", "#fff"];

    const state = this.shadowRoot.querySelector(".state");
    state.textContent = text;
    state.setAttribute("fill", color);
    this.card.classList.toggle("playing", playing === "on");
    this.shadowRoot.querySelector("[data-key=sound_card] ha-icon").setAttribute("icon",
      soundCard?.state === "on" ? "mdi:check-network-outline" : "mdi:close-network-outline");
    for (const [key, label] of [["sound_card", "Sound card"], ["listeners", "Listeners"]]) {
      const entity = hass.states[this.ids[key]];
      this.shadowRoot.querySelector(`[data-key=${key}] span`).textContent =
        `${label}: ${entity ? hass.formatEntityState(entity) : "-"}`;
    }
  }

  getCardSize() {
    return 4;
  }

  static getStubConfig() {
    return {};
  }
}

// Home Assistant replaces customElements while it starts, and a card that was
// defined before that is lost. So wait until Home Assistant itself is defined.
customElements.whenDefined("home-assistant").then(() =>
  window.customElements.define("vinyl-streamer-card", VinylStreamerCard));

window.customCards ??= [];
window.customCards.push({
  type: "vinyl-streamer-card",
  name: "Vinyl Streamer",
  description: "Shows a spinning record while your turntable plays.",
  preview: true,
});
