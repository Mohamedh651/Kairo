# Third-Party Notices

Kairo uses the following third-party components:

## BPE Tokenizer (Kairo/ML/BPETokenizer.swift, BPETokenizer+Reading.swift)

Source: Apple's `ml-stable-diffusion` project (https://github.com/apple/ml-stable-diffusion),
reused here for CLIP-compatible byte-pair-encoding tokenization.

```
MIT License

Copyright (c) 2024 Apple Inc.

Permission is hereby granted, free of charge, to any person obtaining a copy of this
software and associated documentation files (the "Software"), to deal in the Software
without restriction, including without limitation the rights to use, copy, modify, merge,
publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons
to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or
substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR
PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE
FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
DEALINGS IN THE SOFTWARE.
```

## CLIP vocabulary/merges assets (Kairo/ML/Resources/vocab.json, merges.txt)

Derived from OpenAI's CLIP BPE vocabulary (https://github.com/openai/CLIP), used to
tokenize search queries in a way compatible with the MobileCLIP text encoder's expected
input format.

## MobileCLIP model (Kairo/ML/Resources/mobileclip_s2_*.mlpackage)

Apple MobileCLIP-S2, Core ML export from https://huggingface.co/apple/coreml-mobileclip
(research repo: https://github.com/apple/ml-mobileclip). Model weights are licensed under
Apple's "Apple ML Research Model" terms of use — see
https://github.com/apple/ml-mobileclip/blob/main/LICENSE_weights_data. Intended here for
personal/portfolio, non-commercial use.

## Architecture reference

The overall on-device CLIP semantic photo search approach (Core ML image/text encoders +
brute-force cosine similarity over cached embeddings) follows the design proven by the
open-source app **Queryable** (https://github.com/mazzzystar/Queryable, MIT License,
Copyright (c) 2023 Ke Fang). No application code from Queryable is reused directly beyond
the Apple-authored tokenizer files noted above, which Queryable also incorporated from
`ml-stable-diffusion`.
