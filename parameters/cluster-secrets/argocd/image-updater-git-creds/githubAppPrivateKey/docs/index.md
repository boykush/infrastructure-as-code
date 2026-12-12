# /cluster-secrets/argocd/image-updater-git-creds/githubAppPrivateKey

Argo CD Image Updater が main へ digest を書き戻すときに使う GitHub App
（[boykush-image-updater](https://backstage.boykush.com/catalog/default/resource/boykush-image-updater)）の private key（PEM）。
期限は無く、漏れたかもしれないとき・App を作り直したときに入れ替える。

## 新しい鍵を作る

1. [GitHub の App 一覧](https://github.com/settings/apps) で App を開く。
2. Private keys の **Generate a private key** で新しい鍵を足す。PEM がダウンロードされる。古い鍵はまだ消さない。
3. PEM のパスを AI に伝える。**PEM は GitHub にも置かない。**

## 古い鍵を消す

AI から「新しい鍵で通った」と聞いたら、同じ画面で古い鍵を **Delete** し、手元の PEM も消す。
