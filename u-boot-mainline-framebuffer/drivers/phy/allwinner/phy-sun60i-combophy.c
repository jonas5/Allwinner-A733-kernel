// SPDX-License-Identifier: GPL-2.0+
/*
 * Allwinner A733 (sun60i) Cadence ComboPHY DP & AUX_HPD PHY driver for U-Boot
 */

#include <dm.h>
#include <generic-phy.h>
#include "../../video/drm/phy-dp.h"
#include <asm/io.h>
#include <linux/delay.h>
#include <dm/device_compat.h>

#define COMB0_PHY_PINS_LINK_CTRL0		0x0000
#define   PHY0_TYPEC_CONN_DIR			BIT(12)
#define COMB0_PHY_PINS_LINK_CTRL2		0x0008
#define   PHY0_IDDQ_EN_SEL			BIT(1)
#define   PHY0_IDDQ_EN_SOFT			BIT(0)
#define COMB0_PHY_PINS_LINK_STUS0		0x0900

#define COMB0_REG_PHYPINS_LINK_CTRL0(top_reg)	((top_reg) + COMB0_PHY_PINS_LINK_CTRL0)
#define COMB0_REG_PHYPINS_LINK_CTRL2(top_reg)	((top_reg) + COMB0_PHY_PINS_LINK_CTRL2)

#define TYPEC_ORIENTATION_NONE		0
#define TYPEC_ORIENTATION_NORMAL	1
#define TYPEC_ORIENTATION_REVERSE	2
#define MAX_LANE_NO			3
#define MAX_LANE_CNT			4
#define MAX_SWING 4
#define MAX_PRE 4

struct dp_signal_level {
	u16 lane_txdrv[MAX_LANE_CNT];
	u16 lane_mgnfs[MAX_LANE_CNT];
	u16 lane_cpost[MAX_LANE_CNT];
};

#define DP_TXDRV(r0, r1, r2, r3) \
	.lane_txdrv[0] = r0, \
	.lane_txdrv[1] = r1, \
	.lane_txdrv[2] = r2, \
	.lane_txdrv[3] = r3,

#define DP_MGNFS(r0, r1, r2, r3) \
	.lane_mgnfs[0] = r0, \
	.lane_mgnfs[1] = r1, \
	.lane_mgnfs[2] = r2, \
	.lane_mgnfs[3] = r3,

#define DP_CPOST(r0, r1, r2, r3) \
	.lane_cpost[0] = r0, \
	.lane_cpost[1] = r1, \
	.lane_cpost[2] = r2, \
	.lane_cpost[3] = r3,




#define DP_MGNFS(r0, r1, r2, r3) \
	.lane_mgnfs[0] = r0, \
	.lane_mgnfs[1] = r1, \
	.lane_mgnfs[2] = r2, \
	.lane_mgnfs[3] = r3,

#define DP_CPOST(r0, r1, r2, r3) \
	.lane_cpost[0] = r0, \
	.lane_cpost[1] = r1, \
	.lane_cpost[2] = r2, \
	.lane_cpost[3] = r3,


static struct dp_signal_level dp_lv_table_5g4[MAX_SWING][MAX_PRE] = {
	/* sw-0 */
	{
		{
			/* sw-0 pre-0 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0025, 0x0024, 0x0024, 0x0025)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-0 pre-1 */
			DP_TXDRV(0x00A3, 0x00A3, 0x00A3, 0x00A3)
			DP_MGNFS(0x001E, 0x001D, 0x001D, 0x001E)
			DP_CPOST(0x000A, 0x000A, 0x000A, 0x000A)
		},
		{
			/* sw-0 pre-2 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0011, 0x0010, 0x0010, 0x0011)
			DP_CPOST(0x001C, 0x001C, 0x001C, 0x001C)
		},
		{
			/* sw-0 pre-3 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0001, 0x0000, 0x0000, 0x0001)
			DP_CPOST(0x0027, 0x0027, 0x0027, 0x0027)
		},
	},
	/* sw-1 */
	{
		{
			/* sw-1 pre-0 */
			DP_TXDRV(0x0002, 0x0002, 0x0002, 0x0002)
			DP_MGNFS(0x001D, 0x001C, 0x001C, 0x001D)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-1 pre-1 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0012, 0x0011, 0x0011, 0x0012)
			DP_CPOST(0x000A, 0x000A, 0x000A, 0x000A)
		},
		{
			/* sw-1 pre-2 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0001, 0x0000, 0x0000, 0x0001)
			DP_CPOST(0x001E, 0x001E, 0x001E, 0x001E)
		},
		{
			/* sw-1 pre-3 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0001, 0x0000, 0x0000, 0x0001)
			DP_CPOST(0x001E, 0x001E, 0x001E, 0x001E)
		},
	},
	/* sw-2 */
	{
		{
			/* sw-2 pre-0 */
			DP_TXDRV(0x0002, 0x0002, 0x0002, 0x0002)
			DP_MGNFS(0x0010, 0x000F, 0x000F, 0x0010)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-2 pre-1 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x000F, 0x000F, 0x000F, 0x000F)
		},
		{
			/* sw-2 pre-2 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x000F, 0x000F, 0x000F, 0x000F)
		},
		{
			/* sw-2 pre-3 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x000F, 0x000F, 0x000F, 0x000F)
		},
	},
	/* sw-3 */
	{
		{
			/* sw-3 pre-0 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-3 pre-1 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-3 pre-2 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-3 pre-3 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
	},

};

static struct dp_signal_level dp_lv_table_2g7[MAX_SWING][MAX_PRE] = {
	/* sw-0 */
	{
		{
			/* sw-0 pre-0 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0028, 0x0026, 0x0026, 0x0028)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-0 pre-1 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0024, 0x0023, 0x0023, 0x0024)
			DP_CPOST(0x0008, 0x0008, 0x0008, 0x0008)
		},
		{
			/* sw-0 pre-2 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x001C, 0x001B, 0x001B, 0x001C)
			DP_CPOST(0x0016, 0x0016, 0x0016, 0x0016)
		},
		{
			/* sw-0 pre-3 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x000B, 0x000A, 0x000A, 0x000B)
			DP_CPOST(0x0023, 0x0023, 0x0023, 0x0023)
		},
	},
	/* sw-1 */
	{
		{
			/* sw-1 pre-0 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x001F, 0x001E, 0x001E, 0x001F)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-1 pre-1 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x001A, 0x0019, 0x0019, 0x001A)
			DP_CPOST(0x000A, 0x000A, 0x000A, 0x000A)
		},
		{
			/* sw-1 pre-2 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x000A, 0x0009, 0x0009, 0x000A)
			DP_CPOST(0x0019, 0x0019, 0x0019, 0x0019)
		},
		{
			/* sw-1 pre-3 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x000A, 0x0009, 0x0009, 0x000A)
			DP_CPOST(0x0019, 0x0019, 0x0019, 0x0019)
		},
	},
	/* sw-2 */
	{
		{
			/* sw-2 pre-0 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0010, 0x000E, 0x000E, 0x0010)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-2 pre-1 */
			DP_TXDRV(0x0082, 0x0082, 0x0082, 0x0082)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0011, 0x0011, 0x0011, 0x0011)
		},
		{
			/* sw-2 pre-2 */
			DP_TXDRV(0x0082, 0x0082, 0x0082, 0x0082)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0011, 0x0011, 0x0011, 0x0011)
		},
		{
			/* sw-2 pre-3 */
			DP_TXDRV(0x0082, 0x0082, 0x0082, 0x0082)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0011, 0x0011, 0x0011, 0x0011)
		},
	},
	/* sw-3 */
	{
		{
			/* sw-3 pre-0 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-3 pre-1 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-3 pre-2 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-3 pre-3 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
	},

};

static struct dp_signal_level dp_lv_table_1g62[MAX_SWING][MAX_PRE] = {
	/* sw-0 */
	{
		{
			/* sw-0 pre-0 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0027, 0x0027, 0x0027, 0x0027)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-0 pre-1 */
			DP_TXDRV(0x00A2, 0x00A2, 0x00A2, 0x00A2)
			DP_MGNFS(0x0023, 0x0023, 0x0023, 0x0023)
			DP_CPOST(0x000A, 0x000A, 0x000A, 0x000A)
		},
		{
			/* sw-0 pre-2 */
			DP_TXDRV(0x0092, 0x0092, 0x0092, 0x0092)
			DP_MGNFS(0x001A, 0x001A, 0x001A, 0x001A)
			DP_CPOST(0x0016, 0x0016, 0x0016, 0x0016)
		},
		{
			/* sw-0 pre-3 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x000E, 0x000E, 0x000E, 0x000E)
			DP_CPOST(0x0020, 0x0020, 0x0020, 0x0020)
		},
	},
	/* sw-1 */
	{
		{
			/* sw-1 pre-0 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0020, 0x0020, 0x0020, 0x0020)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-1 pre-1 */
			DP_TXDRV(0x00A2, 0x00A2, 0x00A2, 0x00A2)
			DP_MGNFS(0x0019, 0x0018, 0x0018, 0x0019)
			DP_CPOST(0x000C, 0x000C, 0x000C, 0x000C)
		},
		{
			/* sw-1 pre-2 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x000D, 0x000C, 0x000C, 0x000D)
			DP_CPOST(0x0017, 0x0017, 0x0017, 0x0017)
		},
		{
			/* sw-1 pre-3 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x000D, 0x000C, 0x000C, 0x000D)
			DP_CPOST(0x0017, 0x0017, 0x0017, 0x0017)
		},
	},
	/* sw-2 */
	{
		{
			/* sw-2 pre-0 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0010, 0x000F, 0x000F, 0x0010)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-2 pre-1 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0004, 0x0003, 0x0003, 0x0004)
			DP_CPOST(0x0010, 0x0010, 0x0010, 0x0010)
		},
		{
			/* sw-2 pre-2 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0004, 0x0003, 0x0003, 0x0004)
			DP_CPOST(0x0010, 0x0010, 0x0010, 0x0010)
		},
		{
			/* sw-2 pre-3 */
			DP_TXDRV(0x00B2, 0x00B2, 0x00B2, 0x00B2)
			DP_MGNFS(0x0004, 0x0003, 0x0003, 0x0004)
			DP_CPOST(0x0010, 0x0010, 0x0010, 0x0010)
		},
	},
	/* sw-3 */
	{
		{
			/* sw-3 pre-0 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-3 pre-1 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-3 pre-2 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
		{
			/* sw-3 pre-3 */
			DP_TXDRV(0x0003, 0x0003, 0x0003, 0x0003)
			DP_MGNFS(0x0000, 0x0000, 0x0000, 0x0000)
			DP_CPOST(0x0000, 0x0000, 0x0000, 0x0000)
		},
	},

};

struct sun60i_combophy_priv {
	void __iomem *top_combo_reg; /* 0x06c06000 */
	void __iomem *top_reg;       /* 0x06c01000 (combo0) or 0x06c01e00 (aux_hpd) */
	void __iomem *phy_reg;       /* 0x06c80000 (combo0) */
	const char *name;
	int orientation;
	bool usb_dp_state;
	u32 link_rate;
	bool ssc_en;
	u32 lane_invert[4];
	u32 lane_remap[4];
	u32 typec_remap[4];
};

static inline void combophy_writew(void __iomem *addr, u16 val)
{
	writew(val, addr);
}

static inline void combophy_set_lbits(void __iomem *addr, u32 shift, u32 width, u32 val)
{
	u32 mask = ((1U << width) - 1) << shift;
	u32 v = readl(addr);

	v &= ~mask;
	v |= (val << shift) & mask;
	writel(v, addr);
}

static void combo0_dp_lane_remap(struct sun60i_combophy_priv *combo0)
{
	u32 val = 0;

	/* PHY0_TYPEC_CONN_DIR handles orientation in hardware; do not double-flip 0xc24 */
	val |= combo0->lane_remap[0] << 0;
	val |= combo0->lane_remap[1] << 4;
	val |= combo0->lane_remap[2] << 8;
	val |= combo0->lane_remap[3] << 12;
	writel(val, combo0->top_combo_reg + 0xc24);
}

static void combo0_dp_lane_invert(struct sun60i_combophy_priv *combo0)
{
	int i;
	u16 val;

	for (i = 0; i < MAX_LANE_CNT; i++) {
		val = readw(combo0->phy_reg + ((0xF000 + (i * 0x100)) << 1));
		val &= ~(1 << 8);
		val |= combo0->lane_invert[i] ? (1 << 8) : 0;
		writew(val, combo0->phy_reg + ((0xF000 + (i * 0x100)) << 1));
	}
}

static void combo0_dp_phy_reset(struct sun60i_combophy_priv *combo0, bool deassert)
{
	u32 phy0_pma_cmn_ready = 0;
	u32 reg_val;
	u32 retry_cnt = 0;

	if (deassert) {
		reg_val = readl(COMB0_REG_PHYPINS_LINK_CTRL2(combo0->top_reg));
		reg_val &= ~(PHY0_IDDQ_EN_SEL | PHY0_IDDQ_EN_SOFT);
		writel(reg_val, COMB0_REG_PHYPINS_LINK_CTRL2(combo0->top_reg));

		writel(0x0, combo0->top_reg + 0x00);
		writel(0x001, combo0->top_reg + 0x00);
		mdelay(1);
		writel(0x101, combo0->top_reg + 0x00);
		mdelay(1);
		writel(0x131, combo0->top_reg + 0x00);
		mdelay(1);

		reg_val = readl(COMB0_REG_PHYPINS_LINK_CTRL0(combo0->top_reg));
		if (combo0->orientation == TYPEC_ORIENTATION_REVERSE)
			reg_val |= PHY0_TYPEC_CONN_DIR;
		else
			reg_val &= ~PHY0_TYPEC_CONN_DIR;
		writel(reg_val, COMB0_REG_PHYPINS_LINK_CTRL0(combo0->top_reg));
		mdelay(1);

		while (phy0_pma_cmn_ready == 0 && ++retry_cnt <= 1000) {
			phy0_pma_cmn_ready = readl(combo0->top_reg + 0x900) & BIT(0);
			udelay(5);
		}

		combophy_set_lbits(combo0->top_combo_reg + 0x4, 0, 1, 1);
		combophy_set_lbits(combo0->top_combo_reg + 0x4, 4, 4, 0xf);
		combophy_set_lbits(combo0->top_combo_reg + 0x4, 8, 4, 0xf);
		combophy_set_lbits(combo0->top_reg + 0x0c, 0, 1, 1);

		phy0_pma_cmn_ready = 0;
		retry_cnt = 0;
		while (phy0_pma_cmn_ready == 0 && ++retry_cnt <= 1000) {
			phy0_pma_cmn_ready = (readl(combo0->top_reg + 0x900) >> 4) & 1;
			udelay(5);
		}
		mdelay(1);
		combophy_set_lbits(combo0->top_reg + 0x0c, 4, 6, 1);

		phy0_pma_cmn_ready = 0;
		retry_cnt = 0;
		while (phy0_pma_cmn_ready == 0 && ++retry_cnt <= 10000) {
			phy0_pma_cmn_ready = (readl(combo0->top_reg + 0x900) >> 8) & 0x3f;
			udelay(5);
		}
		combo0_dp_lane_remap(combo0);
		combo0_dp_lane_invert(combo0);
	} else {
		writel(0x0, combo0->top_reg + 0x00);
		writel(0x0, combo0->top_combo_reg + 0x4);
		writel(0x0, combo0->top_reg + 0x0c);
		mdelay(1);
	}
}

static int combo0_dp_set_rate(struct sun60i_combophy_priv *combo0,
		       struct phy_configure_opts_dp *dp_config)
{
	u32 val;

	if (dp_config->set_rate == 1) {
		/* if in typec STATE_D/F, skip phy configure/reset which has been set */
		if (combo0->usb_dp_state) {
			switch (dp_config->link_rate) {
			case 2700:
				if (combo0->orientation == TYPEC_ORIENTATION_REVERSE) {
					combophy_writew(combo0->phy_reg + (0x01c1 << 1), 0x0701);
					combophy_writew(combo0->phy_reg + (0x40e7 << 1), 0x1);
					combophy_writew(combo0->phy_reg + (0x42e7 << 1), 0x1);
				} else {
					combophy_writew(combo0->phy_reg + (0x01c1 << 1), 0x0701);
					combophy_writew(combo0->phy_reg + (0x44e7 << 1), 0x1);
					combophy_writew(combo0->phy_reg + (0x46e7 << 1), 0x1);
				}
				break;
			case 5400:
				if (combo0->orientation == TYPEC_ORIENTATION_REVERSE) {
					combophy_writew(combo0->phy_reg + (0x01c1 << 1), 0x0601);
					combophy_writew(combo0->phy_reg + (0x40e7 << 1), 0x0);
					combophy_writew(combo0->phy_reg + (0x42e7 << 1), 0x0);
				} else {
					combophy_writew(combo0->phy_reg + (0x01c1 << 1), 0x0601);
					combophy_writew(combo0->phy_reg + (0x44e7 << 1), 0x0);
					combophy_writew(combo0->phy_reg + (0x46e7 << 1), 0x0);
				}
				break;
			case 1620:
			case 8100:
			default:
				printf("[Cadence PHY]: Unsupport link_rate:%d state:%d\n",
					dp_config->link_rate, combo0->usb_dp_state);
				return -EINVAL;
			}
			combo0->link_rate = dp_config->link_rate;
		} else {
			combo0_dp_phy_reset(combo0, false);
			switch (dp_config->link_rate) {
			case 1620:
				// set ref-clk to 26M
				val = readl(COMB0_REG_PHYPINS_LINK_CTRL2(combo0->top_reg));
				val &= ~(PHY0_IDDQ_EN_SEL | PHY0_IDDQ_EN_SOFT);
				writel(val, COMB0_REG_PHYPINS_LINK_CTRL2(combo0->top_reg));

				writel(0x1100001, combo0->top_reg + 0x4);

				//CMN_SSM_BIAS_TMR
				combophy_writew(combo0->phy_reg + (0x0022 << 1), 0x001a);
				//CMN_PLLSM0_PLLPRE_TMR
				combophy_writew(combo0->phy_reg + (0x002A << 1), 0x0034);
				//CMN_PLLSM0_PLLLOCK_TMR
				combophy_writew(combo0->phy_reg + (0x002C << 1), 0x00da);

				//CMN_PLLSM1_PLLPRE_TMR
				combophy_writew(combo0->phy_reg + (0x0032 << 1), 0x0034);
				//CMN_PLLSM1_PLLLOCK_TMR
				combophy_writew(combo0->phy_reg + (0x0034 << 1), 0x00da);

				//CMN_BGCAL_INIT_TMR
				combophy_writew(combo0->phy_reg + (0x0064 << 1), 0x0082);
				//CMN_BGCAL_ITER_TMR
				combophy_writew(combo0->phy_reg + (0x0065 << 1), 0x0082);
				//CMN_IBCAL_INIT_TMR
				combophy_writew(combo0->phy_reg + (0x0074 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x0104 << 1), 0x0020);
				combophy_writew(combo0->phy_reg + (0x0105 << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x010c << 1), 0x0020);
				combophy_writew(combo0->phy_reg + (0x010d << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x0114 << 1), 0x030c);
				combophy_writew(combo0->phy_reg + (0x0115 << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x0124 << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x0125 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x0126 << 1), 0x000f);
				combophy_writew(combo0->phy_reg + (0x0128 << 1), 0x0132);

				combophy_writew(combo0->phy_reg + (0x8044 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8244 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8444 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8644 << 1), 0x001a);

				combophy_writew(combo0->phy_reg + (0x8045 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x8245 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x8445 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x8645 << 1), 0x0082);

				combophy_writew(combo0->phy_reg + (0x804c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x824c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x844c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x864c << 1), 0x001a);

				combophy_writew(combo0->phy_reg + (0x804d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x824d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x844d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x864d << 1), 0x0082);

				combophy_writew(combo0->phy_reg + (0x4123 << 1), 0x0a28);
				combophy_writew(combo0->phy_reg + (0x4323 << 1), 0x0a28);
				combophy_writew(combo0->phy_reg + (0x4523 << 1), 0x0a28);
				combophy_writew(combo0->phy_reg + (0x4723 << 1), 0x0a28);

				//VCO calibration settings.
				combophy_writew(combo0->phy_reg + (0x00c4 << 1), 0x0104);
				combophy_writew(combo0->phy_reg + (0x00c5 << 1), 0x0005);
				combophy_writew(combo0->phy_reg + (0x00c6 << 1), 0x0337);
				combophy_writew(combo0->phy_reg + (0x00c8 << 1), 0x0335);
				combophy_writew(combo0->phy_reg + (0x00c2 << 1), 0x0003);

				combophy_writew(combo0->phy_reg + (0x0084 << 1), 0x0104);
				combophy_writew(combo0->phy_reg + (0x0085 << 1), 0x0005);
				combophy_writew(combo0->phy_reg + (0x0086 << 1), 0x0337);
				combophy_writew(combo0->phy_reg + (0x0088 << 1), 0x0335);
				combophy_writew(combo0->phy_reg + (0x0082 << 1), 0x0003);

				 //PLL lock detect settings
				combophy_writew(combo0->phy_reg + (0x00dc << 1), 0x00cf);
				combophy_writew(combo0->phy_reg + (0x00de << 1), 0x00ce);
				combophy_writew(combo0->phy_reg + (0x00dF << 1), 0x0005);

				combophy_writew(combo0->phy_reg + (0x009c << 1), 0x00cf);
				combophy_writew(combo0->phy_reg + (0x009e << 1), 0x00ce);
				combophy_writew(combo0->phy_reg + (0x009F << 1), 0x0005);

				//DP_LANE_SET as follow
				combophy_writew(combo0->phy_reg + (0xc010 << 1), 0x51d9);
				//phy DP lane enabled
				combophy_writew(combo0->phy_reg + (0xc011 << 1), 0x0100);

				//PHY_PMA_ISO_PLL_CTRL0   cmn_pll1_clk_en
				combophy_writew(combo0->phy_reg + (0xe003 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0xe005 << 1), 0x000B);
				//PHY_PMA_ISO_PLL_CTRL1
				combophy_writew(combo0->phy_reg + (0xe006 << 1), 0x2224);

				//TX_PSC_A0
				combophy_writew(combo0->phy_reg + (0x4100 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4300 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4500 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4700 << 1), 0x00FB);

				//TX_PSC_A2
				combophy_writew(combo0->phy_reg + (0x4102 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4302 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4502 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4702 << 1), 0x04AA);

				//TX_PSC_A3
				combophy_writew(combo0->phy_reg + (0x4102 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4302 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4502 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4702 << 1), 0x04AA);

				//RX all set to 0
				//RX_PSC_A0
				combophy_writew(combo0->phy_reg + (0x8000 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8200 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8400 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8600 << 1), 0x0);

				//RX_PSC_A0
				combophy_writew(combo0->phy_reg + (0x8000 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8202 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8402 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8602 << 1), 0x0);

				//RX_PSC_A0
				combophy_writew(combo0->phy_reg + (0x8002 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8203 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8403 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8603 << 1), 0x0);

				//RX_PSC_CAL
				combophy_writew(combo0->phy_reg + (0x8006 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8206 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8406 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8606 << 1), 0x0);

				//RX_REE_GCSM1_CTRL
				combophy_writew(combo0->phy_reg + (0x8108 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8308 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8508 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8708 << 1), 0x0);

				//RX_REE_GCSM2_CTRL
				combophy_writew(combo0->phy_reg + (0x8110 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8310 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8510 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8710 << 1), 0x0);

				//RX_REE_PERGCSM_CTRL
				combophy_writew(combo0->phy_reg + (0x8118 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8318 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8518 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8718 << 1), 0x0);

				//XCVR_DIAG_BIDI_CTRL  diefferent mode with TX/RX enable
				combophy_writew(combo0->phy_reg + (0x40EA << 1), 0x000F);
				combophy_writew(combo0->phy_reg + (0x42EA << 1), 0x000F);
				combophy_writew(combo0->phy_reg + (0x44EA << 1), 0x000F);
				combophy_writew(combo0->phy_reg + (0x46EA << 1), 0x000F);

				//TX_TXCC_CTRL
				combophy_writew(combo0->phy_reg + (0x4040 << 1), 0x08A4);
				combophy_writew(combo0->phy_reg + (0x4240 << 1), 0x08A4);
				combophy_writew(combo0->phy_reg + (0x4440 << 1), 0x08A4);
				combophy_writew(combo0->phy_reg + (0x4640 << 1), 0x08A4);

				//DRV_DIAG_TX_DRV
				combophy_writew(combo0->phy_reg + (0x40C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x42C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x44C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x46C6 << 1), 0x0003);

				combophy_writew(combo0->phy_reg + (0x4050 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x4250 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x4450 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x4650 << 1), 0x002A);

				combophy_writew(combo0->phy_reg + (0x404C << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x424C << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x444C << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x464C << 1), 0x0000);

				//CMN-pull up-down res cal
				combophy_writew(combo0->phy_reg + (0x0103 << 1), 0x007F);
				combophy_writew(combo0->phy_reg + (0x010B << 1), 0x007F);

				combophy_writew(combo0->phy_reg + (0x4140 << 1), 0x0801);
				combophy_writew(combo0->phy_reg + (0x4340 << 1), 0x0801);
				combophy_writew(combo0->phy_reg + (0x4540 << 1), 0x0801);
				combophy_writew(combo0->phy_reg + (0x4740 << 1), 0x0801);

				//ssc
				if (combo0->ssc_en)
					combophy_writew(combo0->phy_reg + (0x00D8 << 1), 0x0001);
				else
					combophy_writew(combo0->phy_reg + (0x00D8 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x00D9 << 1), 0x04C4);
				combophy_writew(combo0->phy_reg + (0x00DA << 1), 0x006A);
				combophy_writew(combo0->phy_reg + (0x00DB << 1), 0x0004);

				combophy_writew(combo0->phy_reg + (0x0098 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x00D9 << 1), 0x044A);
				combophy_writew(combo0->phy_reg + (0x009A << 1), 0x006b);
				combophy_writew(combo0->phy_reg + (0x009B << 1), 0x0004);

				// pll configure
				combophy_writew(combo0->phy_reg + (0x00d4 << 1), 0x0004);
				combophy_writew(combo0->phy_reg + (0x01C4 << 1), 0x0509);
				combophy_writew(combo0->phy_reg + (0x01C5 << 1), 0x0F00);
				combophy_writew(combo0->phy_reg + (0x01C6 << 1), 0x0F08);

				combophy_writew(combo0->phy_reg + (0x00d0 << 1), 0x0175);
				combophy_writew(combo0->phy_reg + (0x00d1 << 1), 0xD89E);
				combophy_writew(combo0->phy_reg + (0x00d2 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x00d3 << 1), 0x00FA);
				combophy_writew(combo0->phy_reg + (0x01c0 << 1), 0x0002);

				//SET common  PLL1_CLOCK0
				combophy_writew(combo0->phy_reg + (0x1c1 << 1), 0x0F01);
				combophy_writew(combo0->phy_reg + (0x004B << 1), 0x0);

				//dp XCVR(LANE) pll1 seting
				combophy_writew(combo0->phy_reg + (0x40e6 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x42e6 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x44e6 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x46e6 << 1), 0x0001);

				combophy_writew(combo0->phy_reg + (0x40e7 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x42e7 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x44e7 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x46e7 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x40e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0x42e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0x44e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0x46e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0xe006 << 1), 0x2224);

				//PLL0 configure
				combophy_writew(combo0->phy_reg + (0x1A1 << 1), 0x8600);
				combophy_writew(combo0->phy_reg + (0x0094 << 1), 0x0004);
				combophy_writew(combo0->phy_reg + (0x01A4 << 1), 0x0509);
				combophy_writew(combo0->phy_reg + (0x01A5 << 1), 0x0F00);
				combophy_writew(combo0->phy_reg + (0x01A6 << 1), 0x0F08);
				combophy_writew(combo0->phy_reg + (0x0090 << 1), 0x0180);
				combophy_writew(combo0->phy_reg + (0x0091 << 1), 0x9DBA);
				combophy_writew(combo0->phy_reg + (0x0092 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x0093 << 1), 0x0102);
				combophy_writew(combo0->phy_reg + (0x01A0 << 1), 0x0002);
				break;
			case 2160:
				break;
			case 2430:
				break;
			case 2700:
				val = readl(COMB0_REG_PHYPINS_LINK_CTRL2(combo0->top_reg));
				val &= ~(PHY0_IDDQ_EN_SEL | PHY0_IDDQ_EN_SOFT);
				writel(val, COMB0_REG_PHYPINS_LINK_CTRL2(combo0->top_reg));

				writel(0x1100001, combo0->top_reg + 0x4);

				//CMN_SSM_BIAS_TMR
				combophy_writew(combo0->phy_reg + (0x0022 << 1), 0x001a);

				//CMN_PLLSM0_PLLPRE_TMR
				combophy_writew(combo0->phy_reg + (0x002A << 1), 0x0034);
				//CMN_PLLSM0_PLLLOCK_TMR
				combophy_writew(combo0->phy_reg + (0x002C << 1), 0x00da);

				//CMN_PLLSM1_PLLPRE_TMR
				combophy_writew(combo0->phy_reg + (0x0032 << 1), 0x0034);
				//CMN_PLLSM1_PLLLOCK_TMR
				combophy_writew(combo0->phy_reg + (0x0034 << 1), 0x00da);

				//CMN_BGCAL_INIT_TMR
				combophy_writew(combo0->phy_reg + (0x0064 << 1), 0x0082);
				//CMN_BGCAL_ITER_TMR
				combophy_writew(combo0->phy_reg + (0x0065 << 1), 0x0082);
				//CMN_IBCAL_INIT_TMR
				combophy_writew(combo0->phy_reg + (0x0074 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x0104 << 1), 0x0020);
				combophy_writew(combo0->phy_reg + (0x0105 << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x010c << 1), 0x0020);
				combophy_writew(combo0->phy_reg + (0x010d << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x0114 << 1), 0x030c);
				combophy_writew(combo0->phy_reg + (0x0115 << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x0124 << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x0125 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x0126 << 1), 0x000f);
				combophy_writew(combo0->phy_reg + (0x0128 << 1), 0x0132);

				combophy_writew(combo0->phy_reg + (0x8044 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8244 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8444 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8644 << 1), 0x001a);

				combophy_writew(combo0->phy_reg + (0x8045 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x8245 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x8445 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x8645 << 1), 0x0082);

				combophy_writew(combo0->phy_reg + (0x804c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x824c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x844c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x864c << 1), 0x001a);

				combophy_writew(combo0->phy_reg + (0x804d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x824d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x844d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x864d << 1), 0x0082);

				combophy_writew(combo0->phy_reg + (0x4123 << 1), 0x0a28);
				combophy_writew(combo0->phy_reg + (0x4323 << 1), 0x0a28);
				combophy_writew(combo0->phy_reg + (0x4523 << 1), 0x0a28);
				combophy_writew(combo0->phy_reg + (0x4723 << 1), 0x0a28);

				//VCO calibration settings.
				combophy_writew(combo0->phy_reg + (0x00c4 << 1), 0x0104);
				combophy_writew(combo0->phy_reg + (0x00c5 << 1), 0x0005);
				combophy_writew(combo0->phy_reg + (0x00c6 << 1), 0x0337);
				combophy_writew(combo0->phy_reg + (0x00c8 << 1), 0x0335);
				combophy_writew(combo0->phy_reg + (0x00c2 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x0084 << 1), 0x0104);
				combophy_writew(combo0->phy_reg + (0x0085 << 1), 0x0005);
				combophy_writew(combo0->phy_reg + (0x0086 << 1), 0x0337);
				combophy_writew(combo0->phy_reg + (0x0088 << 1), 0x0335);
				combophy_writew(combo0->phy_reg + (0x0082 << 1), 0x0003);

				//PLL lock detect settings
				combophy_writew(combo0->phy_reg + (0x00dc << 1), 0x00cf);
				combophy_writew(combo0->phy_reg + (0x00de << 1), 0x00ce);
				combophy_writew(combo0->phy_reg + (0x00dF << 1), 0x0005);
				combophy_writew(combo0->phy_reg + (0x009c << 1), 0x00cf);
				combophy_writew(combo0->phy_reg + (0x009e << 1), 0x00ce);
				combophy_writew(combo0->phy_reg + (0x009F << 1), 0x0005);

				//DP_LANE_SET
				combophy_writew(combo0->phy_reg + (0xc010 << 1), 0x51d9);
				combophy_writew(combo0->phy_reg + (0xc011 << 1), 0x0100);
				//PHY_PMA_ISO_PLL_CTRL0   cmn_pll1_clk_en
				combophy_writew(combo0->phy_reg + (0xe003 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0xe005 << 1), 0x000B);
				//PHY_PMA_ISO_PLL_CTRL1
				combophy_writew(combo0->phy_reg + (0xe006 << 1), 0x2224);
				//TX_PSC_A0
				combophy_writew(combo0->phy_reg + (0x4100 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4300 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4500 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4700 << 1), 0x00FB);

				//TX_PSC_A2
				combophy_writew(combo0->phy_reg + (0x4102 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4302 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4502 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4702 << 1), 0x04AA);

				//TX_PSC_A3
				combophy_writew(combo0->phy_reg + (0x4102 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4302 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4502 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4702 << 1), 0x04AA);

				//RX all set to 0
				combophy_writew(combo0->phy_reg + (0x8000 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8200 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8400 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8600 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8000 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8202 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8402 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8602 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8002 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8203 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8403 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8603 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8006 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8206 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8406 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8606 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8108 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8308 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8508 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8708 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8110 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8310 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8510 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8710 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8118 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8318 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8518 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8718 << 1), 0x0);

				//XCVR_DIAG_BIDI_CTRL
				combophy_writew(combo0->phy_reg + (0x40EA << 1), 0x000F);
				combophy_writew(combo0->phy_reg + (0x42EA << 1), 0x000F);
				combophy_writew(combo0->phy_reg + (0x44EA << 1), 0x000F);
				combophy_writew(combo0->phy_reg + (0x46EA << 1), 0x000F);

				//TX_TXCC_CTRL
				combophy_writew(combo0->phy_reg + (0x4040 << 1), 0x08A4);
				combophy_writew(combo0->phy_reg + (0x4240 << 1), 0x08A4);
				combophy_writew(combo0->phy_reg + (0x4440 << 1), 0x08A4);
				combophy_writew(combo0->phy_reg + (0x4640 << 1), 0x08A4);

				//DRV_DIAG_TX_DRV
				combophy_writew(combo0->phy_reg + (0x40C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x42C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x44C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x46C6 << 1), 0x0003);

				combophy_writew(combo0->phy_reg + (0x4050 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x4250 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x4450 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x4650 << 1), 0x002A);

				combophy_writew(combo0->phy_reg + (0x404C << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x424C << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x444C << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x464C << 1), 0x0000);

				//CMN-pull up-down res cal
				combophy_writew(combo0->phy_reg + (0x0103 << 1), 0x007F);
				combophy_writew(combo0->phy_reg + (0x010B << 1), 0x007F);

				//ssc
				if (combo0->ssc_en)
					combophy_writew(combo0->phy_reg + (0x00D8 << 1), 0x0001);
				else
					combophy_writew(combo0->phy_reg + (0x00D8 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x00D9 << 1), 0x04C4);
				combophy_writew(combo0->phy_reg + (0x00DA << 1), 0x006A);
				combophy_writew(combo0->phy_reg + (0x00DB << 1), 0x0004);

				combophy_writew(combo0->phy_reg + (0x0098 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x00D9 << 1), 0x045f);
				combophy_writew(combo0->phy_reg + (0x009A << 1), 0x006b);
				combophy_writew(combo0->phy_reg + (0x009B << 1), 0x0004);

				// pll configure
				combophy_writew(combo0->phy_reg + (0x00d4 << 1), 0x0004);
				combophy_writew(combo0->phy_reg + (0x01C4 << 1), 0x0509);
				combophy_writew(combo0->phy_reg + (0x01C5 << 1), 0x0F00);
				combophy_writew(combo0->phy_reg + (0x01C6 << 1), 0x0F08);

				combophy_writew(combo0->phy_reg + (0x00d0 << 1), 0x019f);
				combophy_writew(combo0->phy_reg + (0x00d1 << 1), 0x6276);
				combophy_writew(combo0->phy_reg + (0x00d2 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x00d3 << 1), 0x0116);
				combophy_writew(combo0->phy_reg + (0x01c0 << 1), 0x0002);

				combophy_writew(combo0->phy_reg + (0x1c1 << 1), 0x0701);
				combophy_writew(combo0->phy_reg + (0x004B << 1), 0x0);

				//dp XCVR(LANE) pll1 seting
				combophy_writew(combo0->phy_reg + (0x40e6 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x42e6 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x44e6 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x46e6 << 1), 0x0001);

				combophy_writew(combo0->phy_reg + (0x40e7 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x42e7 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x44e7 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x46e7 << 1), 0x0001);

				combophy_writew(combo0->phy_reg + (0x40e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0x42e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0x44e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0x46e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0xe006 << 1), 0x2224);

				// pll0 configure
				combophy_writew(combo0->phy_reg + (0x1A1 << 1), 0x8600);
				combophy_writew(combo0->phy_reg + (0x0094 << 1), 0x0004);
				combophy_writew(combo0->phy_reg + (0x01A4 << 1), 0x0509);
				combophy_writew(combo0->phy_reg + (0x01A5 << 1), 0x0F00);
				combophy_writew(combo0->phy_reg + (0x01A6 << 1), 0x0F08);
				combophy_writew(combo0->phy_reg + (0x0090 << 1), 0x0180);
				combophy_writew(combo0->phy_reg + (0x0091 << 1), 0x9DBA);
				combophy_writew(combo0->phy_reg + (0x0092 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x0093 << 1), 0x0102);
				combophy_writew(combo0->phy_reg + (0x01A0 << 1), 0x0002);
				break;
			case 3240:
				break;
			case 4320:
				break;
			case 5400:
				val = readl(COMB0_REG_PHYPINS_LINK_CTRL2(combo0->top_reg));
				val &= ~(PHY0_IDDQ_EN_SEL | PHY0_IDDQ_EN_SOFT);
				writel(val, COMB0_REG_PHYPINS_LINK_CTRL2(combo0->top_reg));

				writel(0x1100001, combo0->top_reg + 0x4);

				//CMN_SSM_BIAS_TMR
				combophy_writew(combo0->phy_reg + (0x0022 << 1), 0x001a);
				//CMN_PLLSM0_PLLPRE_TMR
				combophy_writew(combo0->phy_reg + (0x002A << 1), 0x0034);
				//CMN_PLLSM0_PLLLOCK_TMR
				combophy_writew(combo0->phy_reg + (0x002C << 1), 0x00da);
				//CMN_PLLSM1_PLLPRE_TMR
				combophy_writew(combo0->phy_reg + (0x0032 << 1), 0x0034);
				//CMN_PLLSM1_PLLLOCK_TMR
				combophy_writew(combo0->phy_reg + (0x0034 << 1), 0x00da);
				//CMN_BGCAL_INIT_TMR
				combophy_writew(combo0->phy_reg + (0x0064 << 1), 0x0082);
				//CMN_BGCAL_ITER_TMR
				combophy_writew(combo0->phy_reg + (0x0065 << 1), 0x0082);
				//CMN_IBCAL_INIT_TMR
				combophy_writew(combo0->phy_reg + (0x0074 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x0104 << 1), 0x0020);
				combophy_writew(combo0->phy_reg + (0x0105 << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x010c << 1), 0x0020);
				combophy_writew(combo0->phy_reg + (0x010d << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x0114 << 1), 0x030c);
				combophy_writew(combo0->phy_reg + (0x0115 << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x0124 << 1), 0x0007);
				combophy_writew(combo0->phy_reg + (0x0125 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x0126 << 1), 0x000f);
				combophy_writew(combo0->phy_reg + (0x0128 << 1), 0x0132);
				combophy_writew(combo0->phy_reg + (0x8044 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8244 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8444 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8644 << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x8045 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x8245 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x8445 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x8645 << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x804c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x824c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x844c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x864c << 1), 0x001a);
				combophy_writew(combo0->phy_reg + (0x804d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x824d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x844d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x864d << 1), 0x0082);
				combophy_writew(combo0->phy_reg + (0x4123 << 1), 0x0a28);
				combophy_writew(combo0->phy_reg + (0x4323 << 1), 0x0a28);
				combophy_writew(combo0->phy_reg + (0x4523 << 1), 0x0a28);
				combophy_writew(combo0->phy_reg + (0x4723 << 1), 0x0a28);

				//VCO calibration settings.
				combophy_writew(combo0->phy_reg + (0x00c4 << 1), 0x0104);
				combophy_writew(combo0->phy_reg + (0x00c5 << 1), 0x0005);
				combophy_writew(combo0->phy_reg + (0x00c6 << 1), 0x0337);
				combophy_writew(combo0->phy_reg + (0x00c8 << 1), 0x0335);
				combophy_writew(combo0->phy_reg + (0x00c2 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x0084 << 1), 0x0104);
				combophy_writew(combo0->phy_reg + (0x0085 << 1), 0x0005);
				combophy_writew(combo0->phy_reg + (0x0086 << 1), 0x0337);
				combophy_writew(combo0->phy_reg + (0x0088 << 1), 0x0335);
				combophy_writew(combo0->phy_reg + (0x0082 << 1), 0x0003);

				//PLL lock detect settings
				combophy_writew(combo0->phy_reg + (0x00dc << 1), 0x00cf);
				combophy_writew(combo0->phy_reg + (0x00de << 1), 0x00ce);
				combophy_writew(combo0->phy_reg + (0x00dF << 1), 0x0005);
				combophy_writew(combo0->phy_reg + (0x009c << 1), 0x00cf);
				combophy_writew(combo0->phy_reg + (0x009e << 1), 0x00ce);
				combophy_writew(combo0->phy_reg + (0x009F << 1), 0x0005);

				//DP_LANE_SET
				//lane mapping PHY_PMA_LANE_MAP
				combophy_writew(combo0->phy_reg + (0xc010 << 1), 0x51d9);
				//phy DP lane enabled
				combophy_writew(combo0->phy_reg + (0xc011 << 1), 0x0100);
				//PHY_PMA_ISO_PLL_CTRL0   cmn_pll1_clk_en
				combophy_writew(combo0->phy_reg + (0xe003 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0xe005 << 1), 0x000B);
				//PHY_PMA_ISO_PLL_CTRL1
				combophy_writew(combo0->phy_reg + (0xe006 << 1), 0x2224);
				//TX_PSC_A0
				combophy_writew(combo0->phy_reg + (0x4100 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4300 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4500 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4700 << 1), 0x00FB);
				combophy_writew(combo0->phy_reg + (0x4102 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4302 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4502 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4702 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4102 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4302 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4502 << 1), 0x04AA);
				combophy_writew(combo0->phy_reg + (0x4702 << 1), 0x04AA);

				//RX all set to 0
				combophy_writew(combo0->phy_reg + (0x8000 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8200 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8400 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8600 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8000 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8202 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8402 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8602 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8002 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8203 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8403 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8603 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8006 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8206 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8406 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8606 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8108 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8308 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8508 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8708 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8110 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8310 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8510 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8710 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8118 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8318 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8518 << 1), 0x0);
				combophy_writew(combo0->phy_reg + (0x8718 << 1), 0x0);

				//XCVR_DIAG_BIDI_CTRL
				combophy_writew(combo0->phy_reg + (0x40EA << 1), 0x000F);
				combophy_writew(combo0->phy_reg + (0x42EA << 1), 0x000F);
				combophy_writew(combo0->phy_reg + (0x44EA << 1), 0x000F);
				combophy_writew(combo0->phy_reg + (0x46EA << 1), 0x000F);

				//TX_TXCC_CTRL
				combophy_writew(combo0->phy_reg + (0x4040 << 1), 0x08A4);
				combophy_writew(combo0->phy_reg + (0x4240 << 1), 0x08A4);
				combophy_writew(combo0->phy_reg + (0x4440 << 1), 0x08A4);
				combophy_writew(combo0->phy_reg + (0x4640 << 1), 0x08A4);

				//DRV_DIAG_TX_DRV
				combophy_writew(combo0->phy_reg + (0x40C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x42C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x44C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x46C6 << 1), 0x0003);
				combophy_writew(combo0->phy_reg + (0x4050 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x4250 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x4450 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x4650 << 1), 0x002A);
				combophy_writew(combo0->phy_reg + (0x404C << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x424C << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x444C << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x464C << 1), 0x0000);

				//CMN-pull-up-down res cal
				combophy_writew(combo0->phy_reg + (0x0103 << 1), 0x007F);
				combophy_writew(combo0->phy_reg + (0x010B << 1), 0x007F);

				//ssc
				if (combo0->ssc_en)
					combophy_writew(combo0->phy_reg + (0x00D8 << 1), 0x0001);
				else
					combophy_writew(combo0->phy_reg + (0x00D8 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x00D9 << 1), 0x04C4);
				combophy_writew(combo0->phy_reg + (0x00DA << 1), 0x006A);
				combophy_writew(combo0->phy_reg + (0x00DB << 1), 0x0004);

				combophy_writew(combo0->phy_reg + (0x0098 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x00D9 << 1), 0x045f);
				combophy_writew(combo0->phy_reg + (0x009A << 1), 0x006b);
				combophy_writew(combo0->phy_reg + (0x009B << 1), 0x0004);

				// pll configure
				combophy_writew(combo0->phy_reg + (0x00d4 << 1), 0x0004);
				combophy_writew(combo0->phy_reg + (0x01C4 << 1), 0x0509);
				combophy_writew(combo0->phy_reg + (0x01C5 << 1), 0x0F00);
				combophy_writew(combo0->phy_reg + (0x01C6 << 1), 0x0F08);

				combophy_writew(combo0->phy_reg + (0x00d0 << 1), 0x019f);
				combophy_writew(combo0->phy_reg + (0x00d1 << 1), 0x6276);
				combophy_writew(combo0->phy_reg + (0x00d2 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x00d3 << 1), 0x0116);
				combophy_writew(combo0->phy_reg + (0x01c0 << 1), 0x0002);

				//SET common  PLL1_CLOCK0
				combophy_writew(combo0->phy_reg + (0x1c1 << 1), 0x0601);
				combophy_writew(combo0->phy_reg + (0x004B << 1), 0x0);

				//dp XCVR(LANE) pll1 seting
				combophy_writew(combo0->phy_reg + (0x40e6 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x42e6 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x44e6 << 1), 0x0001);
				combophy_writew(combo0->phy_reg + (0x46e6 << 1), 0x0001);

				combophy_writew(combo0->phy_reg + (0x40e7 << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x42e7 << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x44e7 << 1), 0x0000);
				combophy_writew(combo0->phy_reg + (0x46e7 << 1), 0x0000);

				combophy_writew(combo0->phy_reg + (0x40e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0x42e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0x44e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0x46e5 << 1), 0x0019);
				combophy_writew(combo0->phy_reg + (0xe006 << 1), 0x2224);

				combophy_writew(combo0->phy_reg + (0x1A1 << 1), 0x8600);
				combophy_writew(combo0->phy_reg + (0x0094 << 1), 0x0004);
				combophy_writew(combo0->phy_reg + (0x01A4 << 1), 0x0509);
				combophy_writew(combo0->phy_reg + (0x01A5 << 1), 0x0F00);
				combophy_writew(combo0->phy_reg + (0x01A6 << 1), 0x0F08);
				combophy_writew(combo0->phy_reg + (0x0090 << 1), 0x0180);
				combophy_writew(combo0->phy_reg + (0x0091 << 1), 0x9DBA);
				combophy_writew(combo0->phy_reg + (0x0092 << 1), 0x0002);
				combophy_writew(combo0->phy_reg + (0x0093 << 1), 0x0102);
				combophy_writew(combo0->phy_reg + (0x01A0 << 1), 0x0002);
				break;
			case 8100:
				break;
			default:
				printf("[sunxi cadence phy]: not support rate(%d Mb/s) for dp\n", dp_config->link_rate);
				return -1;
			}

			combo0_dp_phy_reset(combo0, true);
			combo0->link_rate = dp_config->link_rate;
		}

	}

	return 0;
}

static int combo0_dp_set_lanes(struct sun60i_combophy_priv *combo0,
			       struct phy_configure_opts_dp *dp_config)
{

	if (dp_config->set_lanes == 1) {
		/* usb plugout would clear congiguration, we should re-config it */
		if (!0) {
			combo0_dp_phy_reset(combo0, false);
			
			combo0_dp_phy_reset(combo0, true);
		}

		/* usb_dp_state need enable all lanes */
		if (combo0->usb_dp_state) {
				combophy_writew(combo0->phy_reg + (0x4011 << 1), 0x0100);
		} else {
			switch (dp_config->lanes) {
			case 1:
				// close lane 321
				combophy_writew(combo0->phy_reg + (0x4011 << 1), 0x0100);
				break;
			case 2:
				// close lane 32
				combophy_writew(combo0->phy_reg + (0x4011 << 1), 0x0100);
				break;
			case 4:
				combophy_writew(combo0->phy_reg + (0x4011 << 1), 0x0100);
				break;
			default:
				printf("[sunxi cadence phy]: not support lanes(%d) for dp\n", dp_config->lanes);
				return -1;;
			}
		}
	}

	return 0;
}

static int combo0_dp_set_sw_pre(struct sun60i_combophy_priv *combo0,
			       struct phy_configure_opts_dp *dp_config)
{
	int i = 0;
	u16 lane_txdrv = 0;
	u16 lane_mgnfs = 0;
	u16 lane_cpost = 0;
	unsigned int sw = 0;
	unsigned int pre = 0;
	u32 offset;

	if (dp_config->set_voltages == 1) {
		/* configure lane before sw-pre */
		for (i = 0; i < dp_config->lanes; i++) {
			if (combo0->usb_dp_state) {
				if (combo0->orientation == TYPEC_ORIENTATION_REVERSE)
					offset = combo0->typec_remap[MAX_LANE_NO - i] * 0x200;
				else
					offset = combo0->typec_remap[i] * 0x200;
				combophy_writew(combo0->phy_reg + ((0x41E7 + offset) << 1), 0x0001);
			} else {
				offset = i * 0x200;
				combophy_writew(combo0->phy_reg + ((0x41E7 + offset) << 1), 0x0001);
			}
		}

		udelay(10);

		for (i = 0; i < dp_config->lanes; i++) {
			if (combo0->usb_dp_state) {
				if (combo0->orientation == TYPEC_ORIENTATION_REVERSE)
					offset = combo0->typec_remap[MAX_LANE_NO - i] * 0x200;
				else
					offset = combo0->typec_remap[i] * 0x200;
				combophy_writew(combo0->phy_reg + ((0x4040 + offset) << 1), 0x08A4);
			} else {
				offset = i * 0x200;
				combophy_writew(combo0->phy_reg + ((0x4040 + offset) << 1), 0x08A4);
			}
		}
		// end of configure

		for (i = 0; i < dp_config->lanes; i++) {
			sw = dp_config->voltage[i];
			pre = dp_config->pre[i];

			switch (combo0->link_rate) {
			case 5400:
				lane_txdrv = dp_lv_table_5g4[sw][pre].lane_txdrv[i];
				lane_mgnfs = dp_lv_table_5g4[sw][pre].lane_mgnfs[i];
				lane_cpost = dp_lv_table_5g4[sw][pre].lane_cpost[i];
				break;
			case 2700:
				lane_txdrv = dp_lv_table_2g7[sw][pre].lane_txdrv[i];
				lane_mgnfs = dp_lv_table_2g7[sw][pre].lane_mgnfs[i];
				lane_cpost = dp_lv_table_2g7[sw][pre].lane_cpost[i];
				break;
			case 1620:
				if (combo0->usb_dp_state) {
					printf("[sunxi cadence phy]: not support rate(%d Mb/s) for dp signal level\n",
					       dp_config->link_rate);
					return -1;
				}
				lane_txdrv = dp_lv_table_1g62[sw][pre].lane_txdrv[i];
				lane_mgnfs = dp_lv_table_1g62[sw][pre].lane_mgnfs[i];
				lane_cpost = dp_lv_table_1g62[sw][pre].lane_cpost[i];
				break;
			default:
				printf("[sunxi cadence phy]: not support rate(%d Mb/s) for dp signal level\n",
				       dp_config->link_rate);
				return -1;
			}

			if (combo0->usb_dp_state) {
				/* FIXME:
				 * this usp_dp param only works if dp->typec connection use
				 * standard hardware design in 733 evb/P50AI */
				if (combo0->orientation == TYPEC_ORIENTATION_REVERSE) {
					offset = combo0->typec_remap[MAX_LANE_NO - i] * 0x400;
					combophy_writew(combo0->phy_reg + (0x818C + offset), lane_txdrv);
					combophy_writew(combo0->phy_reg + (0x80A0 + offset), lane_mgnfs);
					combophy_writew(combo0->phy_reg + (0x8098 + offset), lane_cpost);
				} else {
					offset = combo0->typec_remap[i] * 0x400;
					combophy_writew(combo0->phy_reg + (0x818C + offset), lane_txdrv);
					combophy_writew(combo0->phy_reg + (0x80A0 + offset), lane_mgnfs);
					combophy_writew(combo0->phy_reg + (0x8098 + offset), lane_cpost);
				}
			} else {
				combophy_writew(combo0->phy_reg + (0x818C + (i * 0x400)), lane_txdrv);
				combophy_writew(combo0->phy_reg + (0x80A0 + (i * 0x400)), lane_mgnfs);
				combophy_writew(combo0->phy_reg + (0x8098 + (i * 0x400)), lane_cpost);
			}

		}

		/* configure after sw-pre */
		udelay(10);

		for (i = 0; i < dp_config->lanes; i++) {
			if (combo0->usb_dp_state) {
				if (combo0->orientation == TYPEC_ORIENTATION_REVERSE)
					offset = combo0->typec_remap[MAX_LANE_NO - i] * 0x200;
				else
					offset = combo0->typec_remap[i] * 0x200;
				combophy_writew(combo0->phy_reg + ((0x41E7 + offset) << 1), 0x0000);
			} else {
				offset = i * 0x200;
				combophy_writew(combo0->phy_reg + ((0x41E7 + offset) << 1), 0x0000);
			}
		}
	}

	return 0;
}



static int sun60i_combo0_dp_init(struct phy *phy)
{
	/* Ensure SerDes clocks & resets are enabled */
	writel(readl(0x02002000UL + 0x05c0) | 0x010001ffU, 0x02002000UL + 0x05c0);
	writel(readl(0x07090000UL + 0x016c) | BIT(4), 0x07090000UL + 0x016c);
	writel(0x81000005U, 0x02002000UL + 0x13c0);
	writel(readl(0x02002000UL + 0x13c4) | BIT(16), 0x02002000UL + 0x13c4);
	return 0;
}

static int sun60i_combo0_dp_power_on(struct phy *phy)
{
	struct sun60i_combophy_priv *priv = dev_get_priv(phy->dev);
	u32 ctrl0 = readl(COMB0_REG_PHYPINS_LINK_CTRL0(priv->top_reg));

	if (priv->orientation == TYPEC_ORIENTATION_REVERSE)
		ctrl0 |= PHY0_TYPEC_CONN_DIR;
	else
		ctrl0 &= ~PHY0_TYPEC_CONN_DIR;
	writel(ctrl0, COMB0_REG_PHYPINS_LINK_CTRL0(priv->top_reg));
	combo0_dp_lane_remap(priv);
	combo0_dp_lane_invert(priv);
	writel(readl(COMB0_REG_PHYPINS_LINK_CTRL2(priv->top_reg)) &
	       ~(PHY0_IDDQ_EN_SEL | PHY0_IDDQ_EN_SOFT),
	       COMB0_REG_PHYPINS_LINK_CTRL2(priv->top_reg));
	writew(0x0003, priv->phy_reg + (0xe005 << 1));
	return 0;
}

static int sun60i_combo0_dp_configure(struct phy *phy, void *params)
{
	struct sun60i_combophy_priv *priv = dev_get_priv(phy->dev);
	struct phy_configure_opts_dp *dp_config = params;
	int ret = 0;

	if (!dp_config)
		return 0;
	ret = combo0_dp_set_lanes(priv, dp_config);
	if (ret < 0)
		return ret;
	ret = combo0_dp_set_rate(priv, dp_config);
	if (ret < 0)
		return ret;
	ret = combo0_dp_set_sw_pre(priv, dp_config);
	return ret;
}

static const struct phy_ops sun60i_combo0_dp_ops = {
	.init = sun60i_combo0_dp_init,
	.power_on = sun60i_combo0_dp_power_on,
	.configure = sun60i_combo0_dp_configure,
};


static int husb311_cached_orient = -1;

static int h_twi_wait(u32 base)
{
	int t = 5000;
	while (t--) {
		if (readl((void __iomem *)(ulong)(base + 0x0c)) & BIT(3))
			return 0;
		udelay(1);
	}
	return -1;
}

static int h_twi_rd(u32 base, u8 reg, u8 *buf, int len)
{
	int i;
	writel(BIT(6) | BIT(5) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	if (h_twi_wait(base)) goto err;
	writel((0x4e << 1) | 0, (void __iomem *)(ulong)(base + 0x08));
	writel(BIT(6) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	if (h_twi_wait(base)) goto err;
	if (readl((void __iomem *)(ulong)(base + 0x10)) != 0x18) goto err;
	writel(reg, (void __iomem *)(ulong)(base + 0x08));
	writel(BIT(6) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	if (h_twi_wait(base)) goto err;
	if (readl((void __iomem *)(ulong)(base + 0x10)) != 0x28) goto err;
	writel(BIT(6) | BIT(5) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	if (h_twi_wait(base)) goto err;
	writel((0x4e << 1) | 1, (void __iomem *)(ulong)(base + 0x08));
	writel(BIT(6) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	if (h_twi_wait(base)) goto err;
	if (readl((void __iomem *)(ulong)(base + 0x10)) != 0x40) goto err;
	for (i = 0; i < len; i++) {
		writel(BIT(6) | BIT(3) | ((i < len - 1) ? BIT(2) : 0),
		       (void __iomem *)(ulong)(base + 0x0c));
		if (h_twi_wait(base)) goto err;
		buf[i] = readl((void __iomem *)(ulong)(base + 0x08)) & 0xff;
	}
	writel(BIT(6) | BIT(4) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	udelay(10);
	return 0;
err:
	writel(BIT(6) | BIT(4) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	udelay(10);
	return -1;
}

static int h_twi_wr(u32 base, u8 reg, const u8 *buf, int len)
{
	int i;
	writel(BIT(6) | BIT(5) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	if (h_twi_wait(base)) goto err;
	writel((0x4e << 1) | 0, (void __iomem *)(ulong)(base + 0x08));
	writel(BIT(6) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	if (h_twi_wait(base)) goto err;
	if (readl((void __iomem *)(ulong)(base + 0x10)) != 0x18) goto err;
	writel(reg, (void __iomem *)(ulong)(base + 0x08));
	writel(BIT(6) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	if (h_twi_wait(base)) goto err;
	if (readl((void __iomem *)(ulong)(base + 0x10)) != 0x28) goto err;
	for (i = 0; i < len; i++) {
		writel(buf[i], (void __iomem *)(ulong)(base + 0x08));
		writel(BIT(6) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
		if (h_twi_wait(base)) goto err;
		if (readl((void __iomem *)(ulong)(base + 0x10)) != 0x28) goto err;
	}
	writel(BIT(6) | BIT(4) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	udelay(10);
	return 0;
err:
	writel(BIT(6) | BIT(4) | BIT(3), (void __iomem *)(ulong)(base + 0x0c));
	udelay(10);
	return -1;
}

static int h_pd_tx(u32 base, u8 mtype, int nobj, const u32 *objs, int *mid)
{
	u8 tx[32], al[2] = { 0x74, 0x00 };
	u16 hdr = ((nobj & 7) << 12) | ((*mid & 7) << 9) | (mtype & 0x1f) | (1 << 8) | (2 << 6) | (1 << 5);
	int i, t;

	*mid = (*mid + 1) & 7;
	h_twi_wr(base, 0x10, al, 2);
	tx[0] = 2 + 4 * nobj;
	tx[1] = hdr & 0xff;
	tx[2] = hdr >> 8;
	for (i = 0; i < nobj; i++) {
		tx[3 + i*4 + 0] = objs[i] & 0xff;
		tx[3 + i*4 + 1] = (objs[i] >> 8) & 0xff;
		tx[3 + i*4 + 2] = (objs[i] >> 16) & 0xff;
		tx[3 + i*4 + 3] = (objs[i] >> 24) & 0xff;
	}
	h_twi_wr(base, 0x51, tx, 1 + tx[0]);
	al[0] = 0x30;
	h_twi_wr(base, 0x50, al, 1);
	for (t = 0; t < 200; t++) {
		u8 a[2] = { 0, 0 };
		h_twi_rd(base, 0x10, a, 2);
		if (a[0] & 0x40) { al[0] = 0x40; al[1] = 0; h_twi_wr(base, 0x10, al, 2); return 0; }
		if (a[0] & 0x30) { al[0] = a[0] & 0x70; al[1] = 0; h_twi_wr(base, 0x10, al, 2); return -1; }
		udelay(500);
	}
	return -1;
}

static u32 h_pd_last_o1;
static int h_pd_rx(u32 base, u16 *hdr, int timeout_ms)
{
	int t;
	u8 a[2], rx[4];
	for (t = 0; t < timeout_ms * 2; t++) {
		h_twi_rd(base, 0x10, a, 2);
		if (a[0] & 0x04) {
			h_twi_rd(base, 0x30, rx, 12); h_pd_last_o1 = rx[8]|(rx[9]<<8)|(rx[10]<<16)|(rx[11]<<24);
			a[0] = 0x04; a[1] = 0;
			h_twi_wr(base, 0x10, a, 2);
			*hdr = rx[2] | (rx[3] << 8);
			return 0;
		}
		udelay(500);
	}
	return -1;
}

static int husb311_get_orientation(void)
{
	u32 r_pio = 0x07025000, r_ccu = 0x07010000, i2c = 0x07084000;
	u32 v;
	u8 cc = 0, val;
	int cc2, mid = 0;
	u32 objs[2];
	u16 hdr;

	if (husb311_cached_orient >= 0)
		return husb311_cached_orient;

	/* Pulse PL2 VBUS LOW 100ms then HIGH to reset Type-C sink on warm reboot */
	v = (readl((void __iomem *)(ulong)(r_pio + 0x00)) & ~(0xfU << 8)) | (1U << 8);
	writel(v, (void __iomem *)(ulong)(r_pio + 0x00));
	v = readl((void __iomem *)(ulong)(r_pio + 0x10)) & ~BIT(2);
	writel(v, (void __iomem *)(ulong)(r_pio + 0x10));
	mdelay(100);
	v |= BIT(2);
	writel(v, (void __iomem *)(ulong)(r_pio + 0x10));

	/* PL12/PL13 s_twi1 mux=3 */
	v = (readl((void __iomem *)(ulong)(r_pio + 0x04)) & ~0x00ff0000U) | 0x00330000U;
	writel(v, (void __iomem *)(ulong)(r_pio + 0x04));
	writel(readl((void __iomem *)(ulong)(r_ccu + 0x19c)) | BIT(1) | BIT(17),
	       (void __iomem *)(ulong)(r_ccu + 0x19c));
	writel(1, (void __iomem *)(ulong)(i2c + 0x18));
	udelay(20);
	writel(0, (void __iomem *)(ulong)(i2c + 0x18));
	writel((5 << 3) | 2, (void __iomem *)(ulong)(i2c + 0x14));
	writel(BIT(6), (void __iomem *)(ulong)(i2c + 0x0c));
	udelay(10);

	val = 0x05; h_twi_wr(i2c, 0x1a, &val, 1); /* Rp=1.5A */
	val = 0x99; h_twi_wr(i2c, 0x23, &val, 1); /* Look4Connection */
	udelay(50000);
	h_twi_rd(i2c, 0x1d, &cc, 1);
	cc2 = (((cc >> 2) & 3) == 2);
	husb311_cached_orient = cc2 ? TYPEC_ORIENTATION_REVERSE : TYPEC_ORIENTATION_NORMAL;

	val = cc2 ? 0x01 : 0x00; h_twi_wr(i2c, 0x19, &val, 1);
	val = 0x01; h_twi_wr(i2c, 0x2f, &val, 1); /* SOP RX */

	/* PD3.0 Source_Capabilities (retry 5x) -> VDM DP Alt Mode */
	objs[0] = 0x0801912cU;
	{
		int k, sr = -1, rxr = -1;
		for (k = 0; k < 5; k++) {
			sr = h_pd_tx(i2c, 0x01, 1, objs, &mid);
			if (sr == 0) {
				rxr = h_pd_rx(i2c, &hdr, 60);
				if (rxr == 0 && (hdr & 0x1f) == 0x02)
					break;
			}
			udelay(100000);
		}
		if (sr == 0 && rxr == 0 && (hdr & 0x1f) == 0x02) {
			int em, dc;
			h_pd_tx(i2c, 0x03, 0, NULL, &mid);
			udelay(10000);
			h_pd_tx(i2c, 0x06, 0, NULL, &mid);
			objs[0] = 0xff00a001U; h_pd_tx(i2c, 0x0f, 1, objs, &mid); h_pd_rx(i2c, &hdr, 50);
			objs[0] = 0xff00a002U; h_pd_tx(i2c, 0x0f, 1, objs, &mid); h_pd_rx(i2c, &hdr, 50);
			objs[0] = 0xff01a003U; h_pd_tx(i2c, 0x0f, 1, objs, &mid); h_pd_rx(i2c, &hdr, 50);
			objs[0] = 0xff01a104U; em = h_pd_tx(i2c, 0x0f, 1, objs, &mid); h_pd_rx(i2c, &hdr, 50);
			objs[0] = 0xff01a110U; objs[1] = 1; h_pd_tx(i2c, 0x0f, 2, objs, &mid); h_pd_rx(i2c, &hdr, 50);
			objs[0] = 0xff01a111U; objs[1] = 0x00000406U; dc = h_pd_tx(i2c, 0x0f, 2, objs, &mid); h_pd_rx(i2c, &hdr, 50);
			{
				int w;
				for (w = 0; w < 15; w++) {
					mdelay(100);
					if (h_pd_rx(i2c, &hdr, 20) == 0 && (h_pd_last_o1 & 0x80))
						break;
					objs[0] = 0xff01a110U; objs[1] = 1;
					h_pd_tx(i2c, 0x0f, 2, objs, &mid);
					if (h_pd_rx(i2c, &hdr, 50) == 0 && (h_pd_last_o1 & 0x80))
						break;
				}
			}
		}
	}
	return husb311_cached_orient;
}

static int sun60i_combo0_dp_probe(struct udevice *dev)
{
	struct sun60i_combophy_priv *priv = dev_get_priv(dev);
	u32 v[4];

	priv->name = dev->name;
	priv->top_combo_reg = (void __iomem *)0x06c06000UL;
	priv->top_reg = (void __iomem *)0x06c01000UL;
	priv->phy_reg = (void __iomem *)0x06c80000UL;
	priv->orientation = husb311_get_orientation();
	if (!dev_read_u32_array(dev, "lane_invert", v, 4))
		memcpy(priv->lane_invert, v, sizeof(v));
	if (!dev_read_u32_array(dev, "lane_remap", v, 4))
		memcpy(priv->lane_remap, v, sizeof(v));
	else {
		priv->lane_remap[0] = 0; priv->lane_remap[1] = 1;
		priv->lane_remap[2] = 2; priv->lane_remap[3] = 3;
	}
	if (!dev_read_u32_array(dev, "typec_remap", v, 4))
		memcpy(priv->typec_remap, v, sizeof(v));
	else
		memcpy(priv->typec_remap, priv->lane_remap, sizeof(v));
	return 0;
}

static const struct udevice_id sun60i_combo0_dp_ids[] = {
	{ .compatible = "allwinner,sun60i-a733-combo0-dp-phy" },
	{ }
};

U_BOOT_DRIVER(sun60i_combo0_dp_phy) = {
	.name = "sun60i-combo0-dp-phy",
	.id = UCLASS_PHY,
	.of_match = sun60i_combo0_dp_ids,
	.probe = sun60i_combo0_dp_probe,
	.ops = &sun60i_combo0_dp_ops,
	.priv_auto = sizeof(struct sun60i_combophy_priv),
};

static int sun60i_aux_hpd_power_on(struct phy *phy)
{
	struct sun60i_combophy_priv *priv = dev_get_priv(phy->dev);
	void __iomem *r = priv->top_reg;
	u32 invert = (priv->orientation == TYPEC_ORIENTATION_REVERSE) ? 1 : 0;

	mdelay(10);
	combophy_set_lbits(r + 0x00, 24, 4, 0x3);
	combophy_set_lbits(r + 0x00, 20, 2, 0x3);
	combophy_set_lbits(r + 0x00, 16, 2, 0x3);
	combophy_set_lbits(r + 0x00, 12, 2, 0x1);
	combophy_set_lbits(r + 0x00, 8, 1, 0x1);
	combophy_set_lbits(r + 0x04, 28, 1, 0x0);
	combophy_set_lbits(r + 0x04, 24, 1, 0x0);
	combophy_set_lbits(r + 0x04, 16, 1, 0x0);
	combophy_set_lbits(r + 0x04, 8, 5, 0xe);
	combophy_set_lbits(r + 0x04, 0, 5, 0xd);
	writel(0, r + 0x08);
	(void)invert;
	combophy_set_lbits(r + 0x00, 4, 1, 0x1);
	combophy_set_lbits(r + 0x00, 5, 1, 0x1);
	combophy_set_lbits(r + 0x00, 0, 1, 0x1);
	combophy_set_lbits(r + 0x00, 9, 1, 0x0);
	return 0;
}

static int sun60i_aux_hpd_set_mode(struct phy *phy, enum phy_mode mode, int submode)
{
	struct sun60i_combophy_priv *priv = dev_get_priv(phy->dev);

	combophy_set_lbits(priv->top_reg + 0x00, 8, 1, 0x1);
	combophy_set_lbits(priv->top_reg + 0x00, 9, 1, submode ? 0x1 : 0x0);
	return 0;
}

static const struct phy_ops sun60i_aux_hpd_ops = {
	.power_on = sun60i_aux_hpd_power_on,
	.set_mode = sun60i_aux_hpd_set_mode,
};

static int sun60i_aux_hpd_probe(struct udevice *dev)
{
	struct sun60i_combophy_priv *priv = dev_get_priv(dev);

	priv->name = dev->name;
	priv->top_reg = (void __iomem *)0x06c01e00UL;
	priv->orientation = husb311_get_orientation();
	return 0;
}

static const struct udevice_id sun60i_aux_hpd_ids[] = {
	{ .compatible = "allwinner,sun60i-a733-aux-hpd-phy" },
	{ }
};

U_BOOT_DRIVER(sun60i_aux_hpd_phy) = {
	.name = "sun60i-aux-hpd-phy",
	.id = UCLASS_PHY,
	.of_match = sun60i_aux_hpd_ids,
	.probe = sun60i_aux_hpd_probe,
	.ops = &sun60i_aux_hpd_ops,
	.priv_auto = sizeof(struct sun60i_combophy_priv),
};
