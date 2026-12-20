"""Image generation over an OpenAI-compatible images endpoint."""

from __future__ import annotations

import base64
from urllib.request import urlopen

from openai import OpenAI


class OpenAIImages:
    def __init__(self, api_key: str, base_url: str, model: str):
        self.client = OpenAI(api_key=api_key, base_url=base_url)
        self.model = model

    def generate(self, prompt: str, size: str = "1024x1024") -> bytes:
        response = self.client.images.generate(
            model=self.model, prompt=prompt, size=size, n=1
        )
        item = response.data[0]
        if getattr(item, "b64_json", None):
            return base64.b64decode(item.b64_json)
        if getattr(item, "url", None):
            with urlopen(item.url, timeout=60) as download:
                return download.read()
        raise RuntimeError("image endpoint returned neither b64_json nor a url")
