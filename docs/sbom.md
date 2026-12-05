# Image SBOM

Every release attaches a CycloneDX SBOM per platform image, such as
`excalidraw-room-linux-amd64.cdx.json`, and signs it as an attestation on that
image's digest. `.github/workflows/sbom.yml` generates and signs the SBOMs.
`.github/sbom.json` sets the supplier, the license and the packages each SBOM
must list. The release run fails when one of them is missing.

List the platform digests of a release, then verify one:

```bash
docker buildx imagetools inspect ghcr.io/kitsteam/excalidraw-room:<tag>
gh attestation verify oci://ghcr.io/kitsteam/excalidraw-room@sha256:<platform digest> \
  --repo kitsteam/excalidraw-room \
  --predicate-type https://cyclonedx.org/bom \
  --signer-workflow kitsteam/excalidraw-room/.github/workflows/sbom.yml \
  --source-ref refs/tags/<tag>
```

Scan an SBOM with Grype:

```bash
gh release download <tag> --repo kitsteam/excalidraw-room --pattern '*.cdx.json'
grype sbom:excalidraw-room-linux-amd64.cdx.json
```
