# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
"""Number of listeners."""

from homeassistant.components.sensor import SensorEntity, SensorEntityDescription
from homeassistant.core import HomeAssistant
from homeassistant.helpers.entity_platform import AddConfigEntryEntitiesCallback

from .coordinator import VinylConfigEntry
from .entity import VinylEntity


async def async_setup_entry(
    hass: HomeAssistant,
    entry: VinylConfigEntry,
    async_add_entities: AddConfigEntryEntitiesCallback,
) -> None:
    """Add the sensor."""
    async_add_entities(
        [
            VinylListeners(
                entry.runtime_data,
                SensorEntityDescription(key="listeners", icon="mdi:headphones"),
            )
        ]
    )


class VinylListeners(VinylEntity, SensorEntity):
    """Number of listeners."""

    @property
    def native_value(self) -> int:
        """Return the value."""
        return self.coordinator.data["listeners"]
