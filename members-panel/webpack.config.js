const path = require('path');
const HtmlWebpackPlugin = require('html-webpack-plugin');
const { CleanWebpackPlugin } = require('clean-webpack-plugin');

module.exports = (env, argv) => {
    const mode = argv.mode === 'production' ? 'production' : 'development';
    const apiHost = env['api-host'] ? env['api-host'] : 'http://127.0.0.1:8000';
    const bankHost = env['bank-host'] ? env['bank-host'] : 'http://127.0.0.1:25987';
    const newsletterHost = env['newsletter-host'] ? env['newsletter-host'] : 'http://127.0.0.1:25988';

    return {
        mode,
        entry: path.resolve(__dirname, './src/index.ts'),
        module: {
            rules: [
                {
                    test: /\.scss$/i,
                    use: [
                        "style-loader",
                        {
                            loader: "css-loader",
                            options: {
                                importLoaders: 1,
                                modules: {
                                    namedExport: true,
                                    localIdentName: "[local]--[hash:base64:16]",
                                    exportLocalsConvention: "camelCaseOnly",
                                },
                            },
                        },
                        {
                            loader: "sass-loader",
                            options: { api: "modern" },
                        },
                    ],
                },
                {
                    test: /\.css$/i,
                    use: ["style-loader", "css-loader"],
                },
                {
                    test: /\.(png|jpg|gif|svg)$/,
                    type: 'asset/resource',
                },
                {
                    test: /\.ts$/,
                    use: "ts-loader",
                    exclude: /node_modules/,
                },
            ],
        },
        resolve: {
            extensions: ['.js', '.bs.js', '.ts'],
            // ../shared has no node_modules: resolve its packages from this app.
            modules: ['node_modules', path.resolve(__dirname, 'node_modules')],
        },
        // Same react-datepicker warning as in melon-head/webpack.config.js (optional date-fns-tz).
        ignoreWarnings: [
            (warning) =>
                /node_modules\/react-datepicker\/dist\/index\.es\.js$/.test(warning.module?.resource ?? '') &&
                warning.message === 'Critical dependency: the request of a dependency is an expression' &&
                warning.loc?.start?.line === 138,
        ],
        output: {
            filename: 'bundle-[contenthash].js',
            path: path.resolve(__dirname, 'dist'),
        },
        devServer: {
            port: 3000,
            historyApiFallback: true,
            proxy: {
                '/api/': {
                    target: apiHost,
                    pathRewrite: path => path.replace(/^\/api/g, ""),
                    secure: false,
                    changeOrigin: true,
                },
                // bank_api_url "/bank": the panel asks /bank/api/..., bank-system serves /api/...
                '/bank/': {
                    target: bankHost,
                    pathRewrite: path => path.replace(/^\/bank/g, ""),
                    secure: false,
                    changeOrigin: true,
                },
                // newsletter_api_url "/newsletter": same shape as /bank, newsletter-system serves /api/...
                // Trailing slash: without it the page route /newsletters is proxied too
                '/newsletter/': {
                    target: newsletterHost,
                    pathRewrite: path => path.replace(/^\/newsletter/g, ""),
                    secure: false,
                    changeOrigin: true,
                },
            },
        },
        plugins: [
            new CleanWebpackPlugin(),
            new HtmlWebpackPlugin({
                template: path.resolve(__dirname, "./src/templates/index.html"),
                publicPath: '/',
            }),
        ],
    };
};
