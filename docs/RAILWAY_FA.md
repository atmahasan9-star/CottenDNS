# استقرار CottenDNS روی Railway

این پیکربندی برای استفادهٔ CottenDNS از **DNS-over-TCP** روی Railway است. Railway برای ترافیک غیر HTTP، TCP Proxy می‌دهد و آن را به یک پورت داخلی وصل می‌کند؛ TCP Proxy یک hostname و **پورت بیرونی مشخص** می‌سازد که کلاینت باید دقیقاً از آن استفاده کند ([مستند TCP Proxy](https://docs.railway.com/networking/tcp-proxy)).

> **محدودیت مهم:** این روش جایگزین کامل VPS با DNS عمومی نیست. Railway این سرویس را از راه UDP/53 عمومی نمی‌کند و پورت بیرونی TCP Proxy هم معمولاً 53 نیست. بنابراین delegation استاندارد NS برای این tunnel کار نمی‌کند. در عوض، کلاینت CottenDNS مستقیماً به hostname و پورت TCP Proxy وصل می‌شود. برای DNS authoritative معمولی، UDP/53 یا استفاده از resolverهای عادی، از VPS استفاده کنید.

## ۱. Deploy و ذخیرهٔ پایدار کلید

مخزن را در Railway به‌عنوان سرویس جدید متصل کنید؛ Railway از `Dockerfile` ریشه استفاده می‌کند. در Settings سرویس، healthcheck path را روی `/healthz` بگذارید. این راهنما عمداً به `railway.json` تکیه نمی‌کند؛ مستندات فعلی Railway فایل‌های Config as Code را legacy اعلام کرده‌اند و استفاده از تنظیمات داشبورد برای سرویس جدید پایدارتر است ([مستند Healthchecks](https://docs.railway.com/deployments/healthchecks)).

برای سرویس یک **Volume** با mount path زیر بسازید:

```text
/data
```

فایل تنظیمات و `encrypt_key.txt` در این مسیر نگه داشته می‌شوند؛ Volume Railway برای نگه‌داری داده بین deployهاست ([مستند Volumes](https://docs.railway.com/volumes)). کلید را به کلاینت‌ها منتقل کنید و آن را در مخزن یا log عمومی نگذارید.

در Variables سرویس این مقدار را اضافه کنید:

```dotenv
COTTENDNS_DOMAIN=t.example.net
```

مقدار را با دامنه‌ای که در تنظیمات کلاینت قرار می‌دهید یکسان نگه دارید. برای این مسیر، لازم نیست برای `t.example.net` رکورد NS یا A بسازید؛ این نام داخل درخواست tunnel استفاده می‌شود، نه برای پیدا کردن سرور در DNS عمومی.

## ۲. شبکه و پورت‌ها

در Settings → Networking:

1. یک Railway HTTP domain بسازید تا health check روی متغیر `PORT` در دسترس باشد.
2. یک **TCP Proxy** بسازید و پورت داخلی `5353` را انتخاب کنید.
3. فقط **یک replica** نگه دارید. TCP Proxy ترافیک ورودی را بین replicaها به‌صورت تصادفی پخش می‌کند؛ نشست‌های CottenDNS داخل حافظهٔ هر سرور هستند و بین replicaها مشترک نیستند.

وقتی TCP Proxy ساخته شود، Railway مقدار `RAILWAY_TCP_APPLICATION_PORT` را می‌دهد. entrypoint مخزن همان مقدار را برای listener مشترک UDP/TCP CottenDNS تنظیم می‌کند. پورت HTTP healthcheck (`PORT`) و پورت TCP Proxy باید متفاوت باشند؛ entrypoint در صورت برخورد، شروع را متوقف می‌کند. اگر متغیر `RAILWAY_TCP_APPLICATION_PORT` در دسترس نبود، مقدار `COTTENDNS_LISTEN_PORT=5353` را تنظیم کنید و مطمئن شوید پورت داخلی TCP Proxy نیز 5353 است.

Railway می‌تواند HTTP و TCP Proxy را هم‌زمان روی یک سرویس فعال کند. در HTTP domain فقط `/healthz` پاسخ health می‌دهد؛ `/metrics` و جزئیات runtime عمداً روی Railway public domain ارائه نمی‌شوند. healthcheck زمان deploy به آدرس HTTP روی `PORT` فرستاده می‌شود ([مستند Healthchecks](https://docs.railway.com/deployments/healthchecks)).

## ۳. اتصال کلاینت

پس از فعال‌شدن TCP Proxy، hostname و پورت بیرونی آن را از Railway بردارید؛ مانند `shuttle.proxy.rlwy.net:15140`. در فایل `client_resolvers.txt` همان endpoint را بدون `https://` وارد کنید:

```text
shuttle.proxy.rlwy.net:15140
```

در `client_config.toml`، دامنه باید با `COTTENDNS_DOMAIN` یکی باشد و transport روی TCP قرار بگیرد:

```toml
DOMAINS = ["t.example.net"]
RESOLVER_TRANSPORT = "tcp"
RESOLVER_IP_MODE = "auto"
```

از کلاینتی استفاده کنید که پشتیبانی `hostname:port` در `client_resolvers.txt` را دارد؛ این پشتیبانی در همین تغییرات اضافه شده است. `RESOLVER_TRANSPORT = "tcp"` باعث می‌شود کلاینت برای UDPِ غیرقابل‌دسترسی وقت تلف نکند.

## چه چیزی این استقرار پوشش نمی‌دهد؟

- برنامه‌های DNS عادی که فقط به resolverهای عمومی و پورت 53 متصل می‌شوند، به Railway TCP Proxy وصل نخواهند شد.
- رکورد NS برای هدایت DNS عمومی به TCP Proxy کافی نیست؛ DNS رکورد NS پورت دلخواه TCP Proxy را حمل نمی‌کند.
- ورودی UDP/53 از طریق این پیکربندی در دسترس نیست؛ این روش مخصوص کلاینت CottenDNS با transport برابر `tcp` است.
- در deployهایی که Volume متصل است، Railway ممکن است هنگام جایگزینی سرویس وقفهٔ کوتاهی داشته باشد.
