/* ============================================================================
 * VT_CSS_FALLBACK_V3 —— constructable stylesheet 不支持时的兜底（纯补丁片段）
 *
 * ★ v39：只追加到上游 overview.js / firewall.js 末尾，不覆盖上游全文。
 *   上游 v1.1.1 到 v1.3.1 的 loadCss() 都只在
 *   `('adoptedStyleSheets' in document)` 时注入，否则直接 return ——
 *   老浏览器 / 部分 WebView 下整个统计界面没有任何样式，看起来像错乱。
 *   这里独立注入一份普通 <style>，不改动上游函数，任何版本都安全。
 *   marker 防重复；L 是 LuCI 全局（上游 loadCss 也在同一作用域用它）。
 * ============================================================================ */
(function () {
	if (!('adoptedStyleSheets' in document) || typeof CSSStyleSheet !== 'function') {
		try {
			fetch(L.resource('vantage/app.css') + '?v=' + L.env.resource_version)
				.then(function (r) { return r.ok ? r.text() : ''; })
				.then(function (t) {
					if (!t) return;
					var el = document.createElement('style');
					el.setAttribute('data-vt-css-fallback', '1');
					el.textContent = t;
					document.head.appendChild(el);
				})
				.catch(function () {});
		} catch (e) {}
	}
})();
