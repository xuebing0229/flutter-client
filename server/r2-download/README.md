# Internal R2 download gateway

Deploy worker.mjs to adventurers-guild-download, binding RELEASES to the
private Standard bucket adventurers-guild-releases. Keep Workers Free, do
not enable public r2.dev or a bucket custom domain. The Worker custom
domain is guild-download.apixb.top. The Worker has no upload/list/delete
routes and makes at most one R2 read per request.

The uploader refuses to exceed a conservative 3 GB bucket projection,
verifies immutable objects byte-for-byte, and only prunes known completed
releases after activation. Keep other bucket access restricted. This is
not an account-wide billing hard cap; R2 usage outside this pipeline and
Workers plan changes are outside these protections.
