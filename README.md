# swat-release-poc

Mock repository for a tag-based release proof of concept on Snowflake:
step SQL is read at run time from a Git repository object, environments point
at a release tag, and each run is pinned to the tag's commit.

- `steps/` step SQL files
- `deploy/deploy.sql` control objects (re-runnable)
