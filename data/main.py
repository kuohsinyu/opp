import pandas as pd
import os
import matplotlib.pyplot as plt

# 1. Get the current working directory
current_dir = os.path.dirname(os.path.abspath(__file__))

seattle_path = os.path.join(current_dir, "wa_seattle_2020_04_01.csv")
tx_path = os.path.join(current_dir, "tx_county_centroids.csv")

print("==== 1. Start processing data ====")

# 2. Read Seattle raw data and compute its centroid
seattle_raw = pd.read_csv(seattle_path)
mean_lat = seattle_raw['lat'].dropna().mean()
mean_lon = seattle_raw['lng'].dropna().mean()

# Create a Seattle centroid DataFrame
seattle_centroid = pd.DataFrame([{
    'county_name': 'seattle (city)',
    'lat': mean_lat,
    'lon': mean_lon
}])

# 3. Read Texas data and combine it with Seattle
tx_centroids = pd.read_csv(tx_path)
combined_df = pd.concat([tx_centroids, seattle_centroid], ignore_index=True)

# Save the combined CSV
output_csv_path = os.path.join(current_dir, "combined_centroids_with_seattle.csv")
combined_df.to_csv(output_csv_path, index=False)
print(f" Excel data saved to: {output_csv_path}")


print("\n==== 2. Start plotting tightly aligned side-by-side charts ====")

# 4. Create a 1x2 subplot layout to avoid wide axis spacing between the two maps
fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14, 6))

# ---- Left plot: Texas county centroids ----
tx_data = combined_df[combined_df['county_name'] != 'seattle (city)']
ax1.scatter(tx_data['lon'], tx_data['lat'], color='royalblue', alpha=0.6, label='Texas Counties', edgecolors='k', s=40)
ax1.set_title("Texas Counties Centroids", fontsize=12, fontweight='bold')
ax1.set_xlabel("Longitude")
ax1.set_ylabel("Latitude")
ax1.grid(True, linestyle='--', alpha=0.5)
# Automatically tighten axis limits to avoid extra margin
ax1.axis('tight') 

# ---- Right plot: Seattle city location ----
seattle_data = combined_df[combined_df['county_name'] == 'seattle (city)']
ax2.scatter(seattle_data['lon'], seattle_data['lat'], color='crimson', s=300, marker='*', label='Seattle (City)', edgecolors='black')
ax2.set_title("Seattle City Location", fontsize=12, fontweight='bold')
ax2.set_xlabel("Longitude")
ax2.set_ylabel("Latitude")
ax2.grid(True, linestyle='--', alpha=0.5)
ax2.axis('tight')

# Add a global title for the entire figure
plt.suptitle("Geographic Distribution: Texas Counties vs. Seattle", fontsize=16, fontweight='bold', y=0.98)

# 5. Use tight_layout to remove extra padding around axes and margins
plt.tight_layout()

# 6. Save the map as a PNG image file
output_img_path = os.path.join(current_dir, "seattle_vs_texas_map.png")
plt.savefig(output_img_path, dpi=300, bbox_inches='tight')
print(f" Tightly aligned image successfully saved to: {output_img_path}")


print("\n🎉 Completed!")
#plt.show()