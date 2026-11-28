# Push this repository to GitHub

1. On GitHub, create an empty repository named `vibe_packages` under MRJ-dev6. Leave "add README", licence and .gitignore off.
2. In this folder run:

```bash
git init -b main
git add .
git commit -m "Add vibe_analysis, vibe_ipc and vibe_limiter"
git remote add origin https://github.com/MRJ-dev6/vibe_packages.git
git push -u origin main
```

3. The `repository` and `issue_tracker` fields in each pubspec already point to `https://github.com/MRJ-dev6/vibe_packages` (each package to its own `packages/<name>` folder). If you use another owner or repository name, edit them before publishing.
4. Publish each package from its own folder: `cd packages/<name>`, then `dart pub publish --dry-run`, then `dart pub publish`.
