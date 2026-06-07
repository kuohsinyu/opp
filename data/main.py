import pandas as pd
import os
import matplotlib.pyplot as plt

# 1. 取得當前工作路徑
current_dir = os.path.dirname(os.path.abspath(__file__))

seattle_path = os.path.join(current_dir, "wa_seattle_2020_04_01.csv")
tx_path = os.path.join(current_dir, "tx_county_centroids.csv")

print("==== 1. 開始處理數據 ====")

# 2. 讀取西雅圖原始資料並計算中心點
seattle_raw = pd.read_csv(seattle_path)
mean_lat = seattle_raw['lat'].dropna().mean()
mean_lon = seattle_raw['lng'].dropna().mean()

# 建立西雅圖中心點 DataFrame
seattle_centroid = pd.DataFrame([{
    'county_name': 'seattle (city)',
    'lat': mean_lat,
    'lon': mean_lon
}])

# 3. 讀取德州資料並合併
tx_centroids = pd.read_csv(tx_path)
combined_df = pd.concat([tx_centroids, seattle_centroid], ignore_index=True)

# 儲存合併後的 CSV
output_csv_path = os.path.join(current_dir, "combined_centroids_with_seattle.csv")
combined_df.to_csv(output_csv_path, index=False)
print(f" Excel 資料已儲存至: {output_csv_path}")


print("\n==== 2. 開始繪製緊密並排圖表 (解決空格問題) ====")

# 4. 建立 1 行 2 列 的子圖架構，徹底消除兩地過遠造成的軸線空格
fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14, 6))

# ---- 左子圖：德州郡縣中心點 ----
tx_data = combined_df[combined_df['county_name'] != 'seattle (city)']
ax1.scatter(tx_data['lon'], tx_data['lat'], color='royalblue', alpha=0.6, label='Texas Counties', edgecolors='k', s=40)
ax1.set_title("Texas Counties Centroids", fontsize=12, fontweight='bold')
ax1.set_xlabel("Longitude")
ax1.set_ylabel("Latitude")
ax1.grid(True, linestyle='--', alpha=0.5)
# 自動緊密縮放軸限制，不留死角邊距
ax1.axis('tight') 

# ---- 右子圖：西雅圖市中心點 ----
seattle_data = combined_df[combined_df['county_name'] == 'seattle (city)']
ax2.scatter(seattle_data['lon'], seattle_data['lat'], color='crimson', s=300, marker='*', label='Seattle (City)', edgecolors='black')
ax2.set_title("Seattle City Location", fontsize=12, fontweight='bold')
ax2.set_xlabel("Longitude")
ax2.set_ylabel("Latitude")
ax2.grid(True, linestyle='--', alpha=0.5)
ax2.axis('tight')

# 加上全域大標題
plt.suptitle("Geographic Distribution: Texas Counties vs. Seattle", fontsize=16, fontweight='bold', y=0.98)

# 5. 使用 tight_layout 完美去除橫縱軸與邊緣的冗餘空格
plt.tight_layout()

# 6. 將地圖儲存為 PNG 圖片檔案
output_img_path = os.path.join(current_dir, "seattle_vs_texas_map.png")
plt.savefig(output_img_path, dpi=300, bbox_inches='tight')
print(f" 緊密對齊的圖片已成功儲存至: {output_img_path}")


print("\n🎉 執行完畢！")
#plt.show()