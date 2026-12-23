/** C8: 1 món tìm thấy trên mạng, đúng như nguồn trả (chưa phân tích đơn vị). */
export interface MarketHit {
  title: string;
  /** Giá shop ghi, số nguyên đồng. */
  priceVnd: number;
  seller: string;
  imageUrl: string | null;
}

/**
 * Nguồn giá thị trường. Tách khỏi ShopSearchProvider vì KHÔNG được cache: mỗi lần bấm Tìm là 1 lần tra giá mới (ADR-0022).
 */
export interface MarketPriceProvider {
  readonly name: string;
  search(q: string): Promise<MarketHit[]>;
}
