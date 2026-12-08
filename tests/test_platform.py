# SPDX-License-Identifier: Apache-2.0
"""Tests for MLX Platform."""

import platform
import sys

import pytest

pytest.importorskip(
    "token_workshed_nextcore.platform",
    reason="legacy MLX platform module is not part of the current 0.3.0 tree",
)
from tests._mlx_import_safety import probe_mlx_import

HAS_MLX, MLX_IMPORT_REASON = probe_mlx_import("mlx.core")


def test_is_apple_silicon():
    """Test Apple Silicon detection."""
    from token_workshed_nextcore.plugin import is_mlx_available

    if sys.platform == "darwin" and platform.machine() == "arm64":
        # Should be available on Apple Silicon Mac
        # (assuming MLX is installed)
        if not HAS_MLX:
            pytest.skip(MLX_IMPORT_REASON or "MLX import is unavailable")
        assert is_mlx_available()
    else:
        # Should not be available on other platforms
        assert not is_mlx_available()


def test_mlx_platform_properties():
    """Test MLXPlatform class properties."""
    from token_workshed_nextcore.platform import MLXPlatform

    platform_obj = MLXPlatform()

    assert platform_obj.device_name == "mlx"
    assert platform_obj.device_type == "mlx"
    assert platform_obj.dispatch_key == "CPU"
    assert platform_obj.dist_backend == "gloo"
    assert platform_obj.is_mlx()
    assert not platform_obj.is_cuda()
    assert not platform_obj.is_rocm()


def test_get_device_name():
    """Test getting device name."""
    from token_workshed_nextcore.platform import MLXPlatform

    name = MLXPlatform.get_device_name()
    assert isinstance(name, str)
    assert len(name) > 0


def test_get_device_memory():
    """Test getting device memory."""
    from token_workshed_nextcore.platform import MLXPlatform

    memory = MLXPlatform.get_device_total_memory()
    assert isinstance(memory, int)
    assert memory > 0


def test_supported_dtypes():
    """Test supported dtypes."""
    import torch
    from token_workshed_nextcore.platform import MLXPlatform

    platform_obj = MLXPlatform()
    dtypes = platform_obj.supported_dtypes

    assert torch.float32 in dtypes
    assert torch.float16 in dtypes


def test_plugin_entry_point():
    """Test plugin entry point returns correct class path."""
    from token_workshed_nextcore.plugin import mlx_platform_plugin

    if sys.platform != "darwin" or platform.machine() != "arm64":
        pytest.skip("Not on Apple Silicon")

    if not HAS_MLX:
        pytest.skip(MLX_IMPORT_REASON or "MLX import is unavailable")

    result = mlx_platform_plugin()
    assert result == "token_workshed_nextcore.platform.MLXPlatform"


def test_device_info():
    """Test getting device info."""
    from token_workshed_nextcore.plugin import get_mlx_device_info

    info = get_mlx_device_info()

    assert isinstance(info, dict)
    assert "platform" in info
    assert "available" in info
    assert "chip_name" in info
    assert "memory_gb" in info
