# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
"""Record playing and sound card."""

from homeassistant.components.binary_sensor import (
    BinarySensorDeviceClass,
    BinarySensorEntity,
    BinarySensorEntityDescription,
)
from homeassistant.core import HomeAssistant
from homeassistant.helpers.entity_platform import AddConfigEntryEntitiesCallback

from .const import PORT
from .coordinator import VinylConfigEntry
from .entity import VinylEntity


async def async_setup_entry(
    hass: HomeAssistant,
    entry: VinylConfigEntry,
    async_add_entities: AddConfigEntryEntitiesCallback,
) -> None:
    """Add the binary sensors."""
    async_add_entities(
        [
            VinylPlaying(
                entry.runtime_data,
                BinarySensorEntityDescription(
                    key="playing", device_class=BinarySensorDeviceClass.RUNNING
                ),
            ),
            VinylBinarySensor(
                entry.runtime_data,
                BinarySensorEntityDescription(
                    key="sound_card", device_class=BinarySensorDeviceClass.CONNECTIVITY
                ),
            ),
        ]
    )


class VinylBinarySensor(VinylEntity, BinarySensorEntity):
    """A true or false value."""

    @property
    def is_on(self) -> bool:
        """Return the value."""
        return self.coordinator.data[self.entity_description.key]


class VinylPlaying(VinylBinarySensor):
    """Record playing, with the address of the stream for the blueprint."""

    @property
    def extra_state_attributes(self) -> dict[str, str]:
        """Return the address of the stream."""
        return {"stream_url": f"http://{self.coordinator.host}:{PORT}/stream"}
