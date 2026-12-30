import { useEffect, useState } from "react";
import { ArrowLeft, Search, Star, X } from "lucide-react";
import { api, errorMessage, type Category, type Country } from "../api";
import { useApp } from "../store";
import { cx, matchesCountry, splitPrefix } from "../util";

function openCategory(c: Category) {
  const { setKind, select } = useApp.getState();
  setKind(c.kind);
  select({ type: "category", id: c.id, name: c.name });
}

function FavoriteStar({ code }: { code: string }) {
  const on = useApp((s) => s.favoriteCountries.includes(code));
  return (
    <button
      className={cx("icon-btn", "star", on && "on")}
      title={on ? "Remove from favorites" : "Add to favorites"}
      onClick={() => useApp.getState().toggleFavoriteCountry(code)}
    >
      <Star size={16} fill={on ? "currentColor" : "none"} />
    </button>
  );
}

function CountryGrid({ title, countries }: { title: string; countries: Country[] }) {
  if (countries.length === 0) return null;
  return (
    <>
      <div className="section-title">{title}</div>
      <div className="country-grid">
        {countries.map((c) => (
          <div key={c.code} className="country-card">
            <button className="country-open" onClick={() => useApp.getState().openCountry(c.code)}>
              {/* Windows has no flag emoji, so show the code. */}
              <span className="prefix">{c.code}</span>
              <span className="name">{c.name}</span>
              <span className="muted small">{c.categories.length}</span>
            </button>
            <FavoriteStar code={c.code} />
          </div>
        ))}
      </div>
    </>
  );
}

function CountryPage({ country }: { country: Country }) {
  return (
    <div className="countries">
      <div className="row gap">
        <button className="icon-btn" title="All countries" onClick={() => useApp.getState().openCountry(null)}>
          <ArrowLeft size={18} />
        </button>
        <h1>{country.name}</h1>
        <FavoriteStar code={country.code} />
      </div>
      {(["live", "movie"] as const).map((kind) => {
        const items = country.categories.filter((c) => c.kind === kind);
        if (items.length === 0) return null;
        return (
          <div key={kind}>
            <div className="section-title">{kind === "live" ? "Live TV" : "Movies"}</div>
            <div className="country-grid">
              {items.map((c) => (
                <div key={c.id} className="country-card">
                  <button className="country-open" onClick={() => openCategory(c)} title={c.name}>
                    <span className="name">{splitPrefix(c.name).rest}</span>
                    <span className="muted small">{c.channelCount}</span>
                  </button>
                </div>
              ))}
            </div>
          </div>
        );
      })}
    </div>
  );
}

/** Search and favorite countries, and open one to see all its categories. */
export function Countries() {
  const { sourceId, catalogVersion, country, favoriteCountries } = useApp();
  const [countries, setCountries] = useState<Country[] | null>(null);
  const [query, setQuery] = useState("");

  useEffect(() => {
    if (!sourceId) return;
    let cancelled = false;
    api
      .countries(sourceId)
      .then((c) => !cancelled && setCountries(c))
      .catch((e) => !cancelled && useApp.getState().showToast(errorMessage(e), "error"));
    return () => {
      cancelled = true;
    };
  }, [sourceId, catalogVersion]);

  if (!countries) return null;
  const open = countries.find((c) => c.code === country);
  if (open) return <CountryPage country={open} />;

  const visible = countries.filter((c) => matchesCountry(c.searchText, query));
  return (
    <div className="countries">
      <h1>Countries</h1>
      <div className="filter">
        <Search size={14} />
        <input autoFocus placeholder="Search countries" value={query} onChange={(e) => setQuery(e.target.value)} spellCheck={false} />
        {query && (
          <button className="icon-btn tiny" onClick={() => setQuery("")} title="Clear">
            <X size={13} />
          </button>
        )}
      </div>
      <CountryGrid title="Favorites" countries={visible.filter((c) => favoriteCountries.includes(c.code))} />
      <CountryGrid title="All countries" countries={visible.filter((c) => !favoriteCountries.includes(c.code))} />
      {visible.length === 0 && (
        <div className="empty">{countries.length ? "No matching countries." : "None of the categories name a country."}</div>
      )}
    </div>
  );
}
