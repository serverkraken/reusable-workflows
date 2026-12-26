"""Deterministic order shared by all xdist workers for one workflow run."""

import os
import random


def pytest_collection_modifyitems(items):
    random.Random(int(os.environ["SK_TEST_SEED"])).shuffle(items)
