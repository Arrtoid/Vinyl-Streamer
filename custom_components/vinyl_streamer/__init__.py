# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
"""Vinyl Streamer: shows whether a record is playing."""

from pathlib import Path

from homeassistant.components.frontend import add_extra_js_url
from homeassistant.components.http import StaticPathConfig
from homeassistant.const import Platform
from homeassistant.core import HomeAssistant
from homeassistant.helpers import config_validation as cv
from homeassistant.helpers.typing import ConfigType
from homeassistant.loader import async_get_integration

from .const import DOMAIN
from .coordinator import VinylConfigEntry, VinylCoordinator
from .station import async_setup_station

CONFIG_SCHEMA = cv.config_entry_only_config_schema(DOMAIN)
PLATFORMS = [Platform.BINARY_SENSOR, Platform.SENSOR]
CARD_URL = f"/{DOMAIN}/card.js"


def _install_blueprint(hass: HomeAssistant) -> None:
    """Put the automation blueprint where Home Assistant looks for blueprints."""
    name = "turntable_to_speakers.yaml"
    source = Path(__file__).parent / "blueprints" / name
    target = Path(hass.config.path("blueprints", "automation", DOMAIN, name))
    if target.exists() and target.read_bytes() == source.read_bytes():
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(source.read_bytes())


async def async_setup(hass: HomeAssistant, config: ConfigType) -> bool:
    """Add the dashboard card and the blueprint."""
    integration = await async_get_integration(hass, DOMAIN)
    card = Path(__file__).parent / "www" / "card.js"
    await hass.http.async_register_static_paths(
        [StaticPathConfig(CARD_URL, str(card), cache_headers=True)]
    )
    # The version makes browsers load the new card after an update.
    add_extra_js_url(hass, f"{CARD_URL}?v={integration.version}")
    await hass.async_add_executor_job(_install_blueprint, hass)
    return True


async def async_setup_entry(hass: HomeAssistant, entry: VinylConfigEntry) -> bool:
    """Connect to one Vinyl Streamer."""
    coordinator = VinylCoordinator(hass, entry)
    await coordinator.async_config_entry_first_refresh()
    entry.runtime_data = coordinator
    await hass.config_entries.async_forward_entry_setups(entry, PLATFORMS)
    async_setup_station(hass, entry)
    return True


async def async_unload_entry(hass: HomeAssistant, entry: VinylConfigEntry) -> bool:
    """Disconnect from one Vinyl Streamer."""
    return await hass.config_entries.async_unload_platforms(entry, PLATFORMS)
