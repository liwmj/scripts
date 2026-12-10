"""Allow `python3 -m nrf_dongle` as an alternative to the console script."""

from .cli import main

raise SystemExit(main())
