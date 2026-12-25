# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
"""Adds the stream as a radio station in Music Assistant, once."""

from ipaddress import ip_address
import logging

from yarl import URL

from homeassistant.config_entries import (
    SIGNAL_CONFIG_ENTRY_CHANGED,
    ConfigEntry,
    ConfigEntryChange,
    ConfigEntryState,
)
from homeassistant.core import HomeAssistant, callback
from homeassistant.helpers.dispatcher import async_dispatcher_connect

from .const import PORT
from .coordinator import VinylConfigEntry

_LOGGER = logging.getLogger(__name__)

MUSIC_ASSISTANT = "music_assistant"
NAME = "Vinyl"
IMAGE = "https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/vinyl-icon.png"

# Saved in the config entry: the address of the station that was added, or an
# empty text if the user already had one. It is never added a second time, so a
# station that the user removes stays removed.
CONF_STATION = "station"


@callback
def async_setup_station(hass: HomeAssistant, entry: VinylConfigEntry) -> None:
    """Add the station now, or as soon as Music Assistant is connected."""
    busy = False

    async def add(music_assistant: ConfigEntry) -> None:
        nonlocal busy
        if busy or entry.data.get(CONF_STATION) in ("", entry.runtime_data.stream_url):
            return
        busy = True
        try:
            await _async_add_station(hass, entry, music_assistant)
        except Exception as err:  # noqa: BLE001
            # The station is optional, so the sensors must work without it.
            _LOGGER.warning("Could not add the radio station to Music Assistant: %s", err)
        finally:
            busy = False

    @callback
    def changed(change: ConfigEntryChange, other: ConfigEntry) -> None:
        if other.domain == MUSIC_ASSISTANT and other.state is ConfigEntryState.LOADED:
            entry.async_create_background_task(hass, add(other), "vinyl_streamer station")

    entry.async_on_unload(async_dispatcher_connect(hass, SIGNAL_CONFIG_ENTRY_CHANGED, changed))
    for other in hass.config_entries.async_loaded_entries(MUSIC_ASSISTANT):
        changed(ConfigEntryChange.UPDATED, other)


def _is_same_stream(address: str, host: str) -> bool:
    """Tell whether an address is this stream, also when it has a name like vinyl.local."""
    try:
        url = URL(address)
    except ValueError:
        return False
    if url.port != PORT or url.path != "/stream" or not url.host:
        return False
    if url.host == host:
        return True
    try:
        ip_address(url.host)
    except ValueError:
        return True
    return False


async def _async_add_station(
    hass: HomeAssistant, entry: VinylConfigEntry, music_assistant: ConfigEntry
) -> None:
    client = music_assistant.runtime_data.mass
    stream_url = entry.runtime_data.stream_url
    old_url = entry.data.get(CONF_STATION)
    stations = {
        mapping.item_id: radio.item_id
        for radio in await client.music.get_library_radios(provider="builtin", limit=1000)
        for mapping in radio.provider_mappings
    }

    if old_url is None:
        add = not any(_is_same_stream(url, entry.runtime_data.host) for url in stations)
        station = stream_url if add else ""
    else:  # the Pi has a new address
        add = old_url in stations
        station = stream_url

    if add:
        await client.send_command(
            "builtin/add_radio", url=stream_url, name=NAME, image_url=IMAGE
        )
        if old_url:
            await client.music.remove_item_from_library("radio", stations[old_url])
    hass.config_entries.async_update_entry(entry, data={**entry.data, CONF_STATION: station})
